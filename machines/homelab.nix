{
  config,
  lib,
  pkgs,
  ...
}:
let
  compose = "${pkgs.docker}/bin/docker compose -p johnmaguire -f ${./homelab-docker-compose.yaml} --env-file ${
    config.sops.templates."media-stack.env".path
  }";

  # Usage: ntfy-alert SUBJECT < body. Publishes to ntfy.sh, which emails the
  # address in the ntfy_email secret. ntfy.sh only sends email for a logged-in
  # account that has verified the address, so without a token or address (or if
  # ntfy rejects the email, e.g. the 5/day limit) the alert goes to the topic
  # only and the exit status is 1.
  ntfyAlert = pkgs.writeShellApplication {
    name = "ntfy-alert";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.curl
      pkgs.jq
      pkgs.util-linux
    ];
    text = ''
      topic_file=${config.sops.secrets.ntfy_topic.path}
      token_file=${config.sops.secrets.ntfy_token.path}
      email_file=${config.sops.secrets.ntfy_email.path}
      log() { logger -t ntfy-alert -p daemon.err -- "$*"; echo "ntfy-alert: $*" >&2; }

      subject=''${1:?usage: ntfy-alert SUBJECT < body}
      # ntfy turns messages over 4096 bytes into attachments.
      body=$(head -c 3500)

      if [ ! -s "$topic_file" ]; then
        log "no topic in $topic_file; alert not sent: $subject"
        exit 1
      fi
      token=
      if [ -s "$token_file" ]; then token=$(<"$token_file"); fi

      # $1: file holding the email address; /dev/null for no email. Topic, token
      # and address stay out of argv.
      publish() {
        printf '%s' "$body" |
          jq -n --rawfile topic "$topic_file" --rawfile email "$1" \
            --rawfile body /dev/stdin --arg title "$subject" '
              ($email | rtrimstr("\n")) as $to
              | {topic: ($topic | rtrimstr("\n")), title: $title, message: $body, priority: 4}
              + if $to == "" then {} else {email: $to} end' |
          curl -sS --fail-with-body --max-time 20 --retry 3 --retry-connrefused \
            -K <(if [ -n "$token" ]; then printf 'header = "Authorization: Bearer %s"\n' "$token"; fi) \
            --data-binary @- https://ntfy.sh/ 2>&1
      }

      if [ -z "$token" ] || [ ! -s "$email_file" ]; then
        log "ntfy_token or ntfy_email is not set; email skipped: $subject"
      elif err=$(publish "$email_file"); then
        exit 0
      else
        log "publish with email failed ($err); retrying without email: $subject"
      fi
      err=$(publish /dev/null) || log "publish failed ($err); alert not sent: $subject"
      exit 1
    '';
  };
in
{
  imports = [ ./homelab-hardware.nix ];

  networking.hostName = "homelab";
  # Required by ZFS; any stable 8-hex-digit value.
  networking.hostId = "2e37df79";

  # 8096: Jellyfin web/API; 7359/udp: Jellyfin client auto-discovery.
  # 6881: qBittorrent peer port — without it the client is unconnectable and
  # can't seed (HnR risk on private trackers). Router must forward it too.
  networking.firewall.allowedTCPPorts = [ 8080 8096 9696 6881 ];
  networking.firewall.allowedUDPPorts = [ 6881 7359 ];

  # mDNS: reach the box as homelab.local on the LAN
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    settings = {
      # LAN only; otherwise homelab.local can resolve to a Docker bridge address.
      server.allow-interfaces = [ "eno1" ];
      publish = {
        disable-publishing = false;
        publish-addresses = true;
        publish-workstation = true;
      };
    };
  };

  # Media files are owned by uid/gid 1000; keep them matching.
  users.users.johnmaguire.uid = 1000;
  users.groups.johnmaguire.gid = 1000;
  users.users.johnmaguire.group = "johnmaguire";

  # ZFS: import the existing pool; its datasets keep their own mountpoints.
  boot.supportedFilesystems = [ "zfs" ];
  boot.zfs.extraPools = [ "mediapool" ];
  # Root is ext4, so there is no root pool to force-import.
  boot.zfs.forceImportRoot = false;
  services.zfs.autoScrub.enable = true;
  services.zfs.zed.settings = {
    ZED_NOTIFY_VERBOSE = true; # also report healthy scrubs
    # zed's own ntfy support can't request email, so use its mail hook, which
    # runs `PROG OPTS` with the body on stdin. ADDR only switches the hook on;
    # ntfy-alert picks the real recipient.
    ZED_EMAIL_ADDR = "root";
    ZED_EMAIL_PROG = lib.getExe ntfyAlert;
    ZED_EMAIL_OPTS = "'@SUBJECT@'";
  };

  # RTX 3050 (Ampere): headless NVENC for containers.
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.graphics.enable = true;
  hardware.nvidia = {
    open = true;
    modesetting.enable = true;
  };
  hardware.nvidia-container-toolkit.enable = true;

  virtualisation.docker.autoPrune.enable = true;
  # The weekly prune only removes dangling images. Images pulled by digest (see
  # the compose file) don't count as dangling, so remove unused ones here;
  # `rmi` without --force refuses images that a container uses.
  systemd.services.docker-prune.serviceConfig.ExecStartPost =
    pkgs.writeShellScript "docker-prune-digest-images" ''
      docker=${pkgs.docker}/bin/docker
      $docker image ls -a --digests --format '{{.Tag}} {{.Repository}}@{{.Digest}}' |
        sed -n '/@<none>$/d; s/^<none> \([^<]\)/\1/p' |
        xargs -r -n1 $docker rmi || true
    '';

  # Secrets: encrypted in secrets/homelab.yaml. sshd is off, so sops-nix uses its
  # own age key, generated on first boot. Get its recipient with:
  #   sudo nix shell nixpkgs#age -c age-keygen -y /var/lib/sops-nix/key.txt
  sops = {
    defaultSopsFile = ../secrets/homelab.yaml;
    age.sshKeyPaths = [ ];
    age.keyFile = "/var/lib/sops-nix/key.txt";
    age.generateKey = true;
    secrets.sonarr_api_key = { };
    secrets.radarr_api_key = { };
    # Alerts. The topic name works as a password. Token and email may be empty.
    secrets.ntfy_topic.sopsFile = ../secrets/homelab-alerts.yaml;
    secrets.ntfy_token.sopsFile = ../secrets/homelab-alerts.yaml;
    secrets.ntfy_email.sopsFile = ../secrets/homelab-alerts.yaml;
    templates."media-stack.env".content = ''
      SONARR_API_KEY=${config.sops.placeholder.sonarr_api_key}
      RADARR_API_KEY=${config.sops.placeholder.radarr_api_key}
    '';
  };

  # Media stack: docker compose, managed by systemd. A changed compose file
  # triggers `up -d` on rebuild so only changed containers get recreated.
  # Images are pinned there; Renovate (.github/renovate.json) opens update PRs,
  # and `up -d` pulls images that are missing.
  systemd.services.media-stack = {
    wantedBy = [ "multi-user.target" ];
    requires = [ "docker.service" ];
    after = [
      "docker.service"
      "network-online.target"
      "zfs-mount.service"
    ];
    wants = [ "network-online.target" ];
    unitConfig.RequiresMountsFor = "/home/johnmaguire/hdd/media";
    reloadIfChanged = true;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${compose} up -d --remove-orphans";
      ExecReload = "${compose} up -d --remove-orphans";
      ExecStop = "${compose} down";
    };
  };

  # No sshd here: log in with Tailscale SSH (`sudo tailscale up --ssh` once).
  services.openssh.enable = lib.mkForce false;
  services.tailscale.enable = true;

  # Radarr/Sonarr are on the LAN too, which is fine: Docker's published ports
  # bypass the NixOS firewall. On the tailnet they are Tailscale Services (svc:radarr,
  # svc:sonarr defined in the admin console; the node must be tagged to host
  # them, and the services' hosts set to that tag). tailscaled persists this
  # serve config; the unit just re-asserts it declaratively. Fails until the
  # node is tagged in the admin console.
  systemd.services.tailscale-serve-media = {
    wantedBy = [ "multi-user.target" ];
    requires = [ "tailscaled.service" ];
    after = [ "tailscaled.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # tailscaled reports started before it is connected; serve fails until then.
      ExecStartPre = "${pkgs.tailscale}/bin/tailscale wait";
      ExecStart = toString (
        pkgs.writeShellScript "tailscale-serve-media" ''
          ${pkgs.tailscale}/bin/tailscale serve --service svc:radarr http://localhost:7878
          ${pkgs.tailscale}/bin/tailscale serve --service svc:sonarr http://localhost:8989
        ''
      );
    };
  };

  # Phone access: the login server maps the Tailscale identity to a Rex server
  # running as johnmaguire. The shared server (services.rex.enable) runs
  # terminals as the rex system user, whose shell is nologin, so every
  # terminal exits instantly.
  services.rex.loginServer = {
    enable = true;
    tailscaleServe.enable = true;
    accounts.johnmaguire.principals = [ "tailscale:jm96441n@github" ];
    defaults."tailscale:jm96441n@github" = "johnmaguire";
  };

  # Token-based Cloudflare tunnel (same as `cloudflared service install <token>` on Fedora).
  # Token lives outside the repo: /etc/cloudflared/token (root, mode 600).
  systemd.services.cloudflared = {
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.cloudflared}/bin/cloudflared --no-autoupdate tunnel run --token-file %d/token";
      LoadCredential = "token:/etc/cloudflared/token";
      Restart = "on-failure";
      DynamicUser = true;
    };
  };

  services.smartd = {
    enable = true;
    notifications.mail = {
      enable = true;
      # Skip the mail on stdin (full smartctl output, too long for ntfy) and send
      # smartd's own message instead. ntfy-alert picks the recipient.
      mailer = pkgs.writeShellScript "smartd-ntfy" ''
        ${pkgs.coreutils}/bin/cat >/dev/null
        printf '%s\n' "$SMARTD_FULLMESSAGE" | ${lib.getExe ntfyAlert} "$SMARTD_SUBJECT"
      '';
    };
  };
  services.fwupd.enable = true;

  networking.firewall.trustedInterfaces = [ "tailscale0" ];
}

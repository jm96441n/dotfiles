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
  services.zfs.zed.settings.ZED_NOTIFY_VERBOSE = true;

  # RTX 3050 (Ampere): headless NVENC for containers.
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.graphics.enable = true;
  hardware.nvidia = {
    open = true;
    modesetting.enable = true;
  };
  hardware.nvidia-container-toolkit.enable = true;

  virtualisation.docker.autoPrune.enable = true;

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
    templates."media-stack.env".content = ''
      SONARR_API_KEY=${config.sops.placeholder.sonarr_api_key}
      RADARR_API_KEY=${config.sops.placeholder.radarr_api_key}
    '';
  };

  # Media stack: docker compose, managed by systemd. A changed compose file
  # triggers `up -d` on rebuild so only changed containers get recreated.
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

  # Weekly image updates (replaces watchtower). Reload runs `up -d`, which
  # recreates only containers whose image changed, and fails if the stack is
  # stopped rather than starting it. Prune removes only untagged images.
  systemd.services.media-stack-update = {
    after = [ "media-stack.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = [
        "${compose} pull"
        "${config.systemd.package}/bin/systemctl reload media-stack.service"
        "${pkgs.docker}/bin/docker image prune -f"
      ];
    };
  };
  systemd.timers.media-stack-update = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "Mon 12:30";
      Persistent = true; # catch up after boot if the box was off
    };
  };

  # No sshd here: log in with Tailscale SSH (`sudo tailscale up --ssh` once).
  services.openssh.enable = lib.mkForce false;
  services.tailscale.enable = true;

  # Radarr/Sonarr are tailnet-only, served as Tailscale Services (svc:radarr,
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

  services.smartd.enable = true;
  services.fwupd.enable = true;

  networking.firewall.trustedInterfaces = [ "tailscale0" ];
}

# Host side of the "apps" microVM, which runs personal projects that are public
# on the internet. Imported by homelab only. The guest is homelab-apps-vm.nix.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  tap = "vm-apps"; # also set in homelab-apps-vm.nix
  hostIP = "10.77.0.1";
  guestIP = "10.77.0.2";
  wan = "eno1";

  secret = {
    sopsFile = ../secrets/homelab-apps.yaml;
    restartUnits = [ "microvm@apps.service" ];
  };
  # Read by QEMU, which runs as the microvm user.
  template = content: {
    inherit content;
    owner = "microvm";
    restartUnits = [ "microvm@apps.service" ];
  };
  inherit (config.sops) placeholder;

  removeRules = ''
    iptables -t mangle -D PREROUTING -i ${tap} -j apps-vm-in 2>/dev/null || true
    iptables -t mangle -F apps-vm-in 2>/dev/null || true
    iptables -t mangle -X apps-vm-in 2>/dev/null || true
    iptables -t mangle -D FORWARD -i ${tap} ! -o ${wan} -j DROP 2>/dev/null || true
    iptables -t mangle -D FORWARD -o ${tap} -m conntrack --ctstate NEW -j DROP 2>/dev/null || true
    ip6tables -t mangle -D PREROUTING -i ${tap} -j DROP 2>/dev/null || true
  '';
in
{
  microvm.vms.apps.config = {
    imports = [ ./homelab-apps-vm.nix ];
    microvm.credentialFiles = {
      tunnel-token = config.sops.templates."apps-tunnel-token".path;
      otel-env = config.sops.templates."apps-otel.env".path;
      ironscripture-env = config.sops.templates."apps-ironscripture.env".path;
      movies-env = config.sops.templates."apps-movieswithfriends.env".path;
    };
  };

  # The microvm.nix host module turns this on. It has nothing to merge with one
  # VM, and shared pages can leak information to a guest.
  hardware.ksm.enable = false;

  networking.interfaces.${tap} = {
    useDHCP = false;
    ipv4.addresses = [
      {
        address = hostIP;
        prefixLength = 30;
      }
    ];
  };
  networking.hosts.${guestIP} = [ "apps-vm" ];

  networking.nat = {
    enable = true;
    externalInterface = wan;
    internalIPs = [ "${guestIP}/32" ];
  };

  # The guest may only open connections to the internet: not to this host, the
  # LAN, the tailnet or Docker containers. Nothing but this host may open
  # connections to the guest. These rules are in mangle because it runs before
  # Docker's DNAT and before the filter rules that Docker and Tailscale insert
  # at the top of FORWARD.
  networking.firewall.extraCommands = ''
    ${removeRules}
    iptables -t mangle -N apps-vm-in
    iptables -t mangle -A apps-vm-in -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
    iptables -t mangle -A apps-vm-in ! -s ${guestIP} -j DROP
    iptables -t mangle -A apps-vm-in -m addrtype --dst-type LOCAL -j DROP
    iptables -t mangle -A apps-vm-in -d 0.0.0.0/8,10.0.0.0/8,100.64.0.0/10,127.0.0.0/8,169.254.0.0/16,172.16.0.0/12,192.168.0.0/16,224.0.0.0/3 -j DROP
    iptables -t mangle -A PREROUTING -i ${tap} -j apps-vm-in
    iptables -t mangle -A FORWARD -i ${tap} ! -o ${wan} -j DROP
    iptables -t mangle -A FORWARD -o ${tap} -m conntrack --ctstate NEW -j DROP
    ip6tables -t mangle -A PREROUTING -i ${tap} -j DROP
  '';
  networking.firewall.extraStopCommands = removeRules;

  # Decrypted here with the host's key, then handed to the guest as systemd
  # credentials, so the guest has no key of its own.
  sops.secrets = lib.genAttrs [
    "apps_tunnel_token"
    "honeycomb_api_key"
    "ironscripture_anthropic_api_key"
    "ironscripture_bluesky_password"
    "movieswithfriends_db_password"
    "movieswithfriends_db_migration_password"
    "movieswithfriends_session_key"
    "movieswithfriends_tmdb_api_key"
  ] (_: secret);
  sops.templates = {
    "apps-tunnel-token" = template placeholder.apps_tunnel_token;
    "apps-otel.env" = template ''
      HONEYCOMB_API_KEY=${placeholder.honeycomb_api_key}
    '';
    "apps-ironscripture.env" = template ''
      ANTHROPIC_API_KEY=${placeholder.ironscripture_anthropic_api_key}
      BLUESKY_PASSWORD=${placeholder.ironscripture_bluesky_password}
    '';
    "apps-movieswithfriends.env" = template ''
      DB_PASSWORD=${placeholder.movieswithfriends_db_password}
      DB_MIGRATION_PASSWORD=${placeholder.movieswithfriends_db_migration_password}
      SESSION_KEY=${placeholder.movieswithfriends_session_key}
      TMDB_API_KEY=${placeholder.movieswithfriends_tmdb_api_key}
    '';
  };
  # The guest exports database dumps to its "backup" share at 07:15 UTC. Copy
  # them to the pool, where the guest can't change them.
  systemd.services.apps-backup = {
    description = "Copy the apps VM's database dumps to mediapool";
    startAt = "*-*-* 09:00:00 UTC";
    after = [ "zfs-mount.service" ];
    unitConfig.AssertPathIsMountPoint = "/mediapool";
    path = [ pkgs.rsync ];
    script = ''
      umask 077
      src=/var/lib/microvms/apps/backup
      dest=/mediapool/backups/apps
      if [ -z "$(find "$src" -maxdepth 1 -type f -mtime -1)" ]; then
        echo "no dump from the last day in $src" >&2
        exit 1
      fi
      mkdir -p "$dest"
      # The guest controls these files, so don't follow or copy links.
      rsync -rt --no-links --chmod=D700,F600 "$src/" "$dest/$(date +%F)/"
      find "$dest" -mindepth 1 -maxdepth 1 -type d -name '????-??-??' | sort | head -n -14 | xargs -r rm -r
    '';
    serviceConfig.Type = "oneshot";
  };
  systemd.timers.apps-backup.timerConfig.Persistent = true;
}

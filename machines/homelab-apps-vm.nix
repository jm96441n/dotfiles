# Guest side of the "apps" microVM on homelab: ironscripture and
# movieswithfriends as containers, plus the services they need. All of it
# listens on loopback; the only way in from the internet is the Cloudflare
# tunnel. Log in from homelab with `ssh root@apps-vm`.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  mac = "02:00:00:77:00:02";
  ports = {
    ironscripture = 4000;
    movieswithfriends = 4001;
    nats = 4222;
    # One OTLP/gRPC port per app, so each app's metrics get their own dataset.
    otlpIronscripture = 4317;
    otlpMovieswithfriends = 4327;
  };
  ironscriptureUid = 2000;
  # Credentials passed in by the host (microvm.credentialFiles).
  credential = name: "/run/credentials/@system/${name}";

  # CI pushes :main to GHCR and podman-auto-update.timer deploys it.
  app =
    { name, port, ... }@args:
    {
      image = "ghcr.io/jm96441n/${name}:main";
      labels."io.containers.autoupdate" = "registry";
      networks = [ "host" ]; # reaches the services on loopback
      capabilities.ALL = false;
      extraOptions = [
        "--read-only"
        "--security-opt=no-new-privileges"
        "--memory=1g"
      ];
      environment = {
        ADDR = "127.0.0.1:${toString port}";
      }
      // args.environment;
    }
    // removeAttrs args [
      "name"
      "port"
      "environment"
    ];
  # Keep trying, so an app comes up by itself once its first image is pushed.
  retry = {
    startLimitIntervalSec = 0;
    serviceConfig = {
      Restart = lib.mkForce "always";
      RestartSec = 30;
    };
  };
in
{
  microvm = {
    hypervisor = "qemu";
    vcpu = 4;
    mem = 8192;
    interfaces = [
      {
        type = "tap";
        id = "vm-apps"; # also set in homelab-apps.nix
        inherit mac;
      }
    ];
    # Everything outside /var is rebuilt at boot.
    volumes = [
      {
        image = "var.img"; # sparse
        mountPoint = "/var";
        size = 40 * 1024;
      }
    ];
    shares = [
      {
        proto = "virtiofs";
        tag = "ro-store";
        source = "/nix/store";
        mountPoint = "/nix/.ro-store";
      }
      {
        proto = "virtiofs";
        tag = "backup";
        source = "backup"; # /var/lib/microvms/apps/backup on the host
        mountPoint = "/backup";
      }
    ];
  };

  networking = {
    hostName = "apps";
    useNetworkd = true;
    useDHCP = false;
    enableIPv6 = false;
    # The host blocks the guest from the LAN and tailnet, DNS included.
    nameservers = [
      "1.1.1.1"
      "1.0.0.1"
    ];
    firewall.allowedTCPPorts = [ 22 ]; # only homelab can reach the guest
  };
  systemd.network.networks."10-uplink" = {
    matchConfig.MACAddress = mac;
    address = [ "10.77.0.2/30" ];
    gateway = [ "10.77.0.1" ];
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
    hostKeys = [
      {
        type = "ed25519";
        path = "/var/lib/ssh/ssh_host_ed25519_key";
      }
    ];
  };
  # johnmaguire@homelab
  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOm4SHZuo2LpxhnoF033OzVyj/nS+hgvzRAEXZ1FOE+i john@jmaguire.tech"
  ];

  services.journald.settings.Journal.SystemMaxUse = "1G";

  ### Apps

  virtualisation.oci-containers = {
    backend = "podman";
    containers.ironscripture = app {
      name = "ironscripture";
      port = ports.ironscripture;
      user = "${toString ironscriptureUid}:${toString ironscriptureUid}";
      volumes = [ "/var/lib/ironscripture:/appdata" ];
      environment = {
        COLLECTOR_ENDPOINT = "127.0.0.1:${toString ports.otlpIronscripture}";
        NATS_ENDPOINT = "nats://127.0.0.1:${toString ports.nats}";
        BLUESKY_HANDLE = "theironscriptures.bsky.social";
        # Off until the old droplet is stopped; otherwise both would post.
        BLUESKY_ENABLED = "false";
      };
      environmentFiles = [ (credential "ironscripture-env") ];
    };
    containers.movieswithfriends = app {
      name = "movieswithfriends";
      port = ports.movieswithfriends;
      environment = {
        COLLECTOR_ENDPOINT = "127.0.0.1:${toString ports.otlpMovieswithfriends}";
        DB_HOST = "127.0.0.1";
        DB_DATABASE_NAME = "movieswithfriends";
        DB_USERNAME = "app_user";
        DB_MIGRATION_USER = "migration_user";
      };
      environmentFiles = [ (credential "movies-env") ];
    };
  };

  users.users.ironscripture = {
    isSystemUser = true;
    uid = ironscriptureUid;
    group = "ironscripture";
  };
  users.groups.ironscripture.gid = ironscriptureUid;
  systemd.tmpfiles.rules = [ "d /var/lib/ironscripture 0750 ironscripture ironscripture -" ];

  systemd.services.podman-ironscripture = lib.mkMerge [
    retry
    {
      # The app never processes jobs if NATS is down when it starts.
      requires = [ "nats.service" ];
      after = [
        "nats.service"
        "opentelemetry-collector.service"
      ];
    }
  ];
  systemd.services.podman-movieswithfriends = lib.mkMerge [
    retry
    {
      requires = [ "movieswithfriends-db.service" ];
      after = [
        "movieswithfriends-db.service"
        "opentelemetry-collector.service"
      ];
    }
  ];

  # Podman's own unit pulls changed images, restarts their services, and rolls
  # back if one doesn't start. It ships with a daily timer.
  systemd.timers.podman-auto-update = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = [
        ""
        "minutely"
      ];
      RandomizedDelaySec = 0;
      AccuracySec = "1s";
    };
  };

  # Same schedule as the old droplet: midnight EST.
  systemd.services.ironscripture-generate = {
    description = "Ask ironscripture to generate the daily verse";
    startAt = "*-*-* 05:00:00 UTC";
    requires = [ "nats.service" ];
    after = [
      "nats.service"
      "podman-ironscripture.service"
    ];
    environment.HOME = "/tmp";
    serviceConfig = {
      Type = "oneshot";
      DynamicUser = true;
      ExecStart = "${lib.getExe pkgs.natscli} --server nats://127.0.0.1:${toString ports.nats} pub ironscripture.verses.generate \"\"";
    };
  };
  systemd.timers.ironscripture-generate.timerConfig = {
    Persistent = true;
    RandomizedDelaySec = 300;
  };

  ### Services

  services.nats = {
    enable = true;
    port = ports.nats;
    settings.host = "127.0.0.1";
  };
  # nats-server doesn't tell systemd when it is ready, so wait for the port.
  systemd.services.nats.postStart = ''
    for _ in $(seq 50); do
      if (: < /dev/tcp/127.0.0.1/${toString ports.nats}) 2>/dev/null; then exit 0; fi
      sleep 0.1
    done
    exit 1
  '';

  services.opentelemetry-collector = {
    enable = true;
    package = pkgs.opentelemetry-collector-contrib;
    settings =
      let
        receiver = port: { protocols.grpc.endpoint = "127.0.0.1:${toString port}"; };
        honeycomb = headers: {
          endpoint = "api.honeycomb.io:443";
          headers = {
            "x-honeycomb-team" = "\${env:HONEYCOMB_API_KEY}";
          }
          // headers;
        };
        pipeline = receivers: exporter: {
          inherit receivers;
          processors = [ "batch" ];
          exporters = [ exporter ];
        };
        apps = [
          "otlp/ironscripture"
          "otlp/movieswithfriends"
        ];
      in
      {
        receivers."otlp/ironscripture" = receiver ports.otlpIronscripture;
        receivers."otlp/movieswithfriends" = receiver ports.otlpMovieswithfriends;
        processors.batch = { };
        exporters."otlp" = honeycomb { };
        exporters."otlp/ironscripture" = honeycomb { "x-honeycomb-dataset" = "ironscripture"; };
        exporters."otlp/movieswithfriends" = honeycomb { "x-honeycomb-dataset" = "movieswithfriends"; };
        service.pipelines = {
          traces = pipeline apps "otlp";
          logs = pipeline apps "otlp";
          "metrics/ironscripture" = pipeline [ "otlp/ironscripture" ] "otlp/ironscripture";
          "metrics/movieswithfriends" = pipeline [ "otlp/movieswithfriends" ] "otlp/movieswithfriends";
        };
      };
  };
  systemd.services.opentelemetry-collector.serviceConfig.EnvironmentFile = credential "otel-env";

  services.postgresql = {
    enable = true;
    package = pkgs.postgresql_17;
    ensureDatabases = [ "movieswithfriends" ];
    ensureUsers = [
      { name = "app_user"; }
      { name = "migration_user"; }
    ];
  };
  # Passwords and grants, from infra/postgres/setup.sh in movieswithfriends.
  # Safe to run again on every boot.
  systemd.services.movieswithfriends-db = {
    description = "Set up the movieswithfriends database";
    requires = [ "postgresql.target" ];
    after = [ "postgresql.target" ];
    path = [ config.services.postgresql.package ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      User = "postgres";
      EnvironmentFile = credential "movies-env";
    };
    script = ''
      psql -v ON_ERROR_STOP=1 -d movieswithfriends <<'SQL'
      \getenv app_password DB_PASSWORD
      \getenv migration_password DB_MIGRATION_PASSWORD
      ALTER ROLE app_user PASSWORD :'app_password';
      ALTER ROLE migration_user PASSWORD :'migration_password' CREATEDB;

      GRANT ALL ON DATABASE movieswithfriends TO migration_user;
      GRANT ALL ON SCHEMA public TO migration_user;

      GRANT CONNECT ON DATABASE movieswithfriends TO app_user;
      GRANT USAGE ON SCHEMA public TO app_user;
      REVOKE CREATE ON SCHEMA public FROM app_user;
      ALTER DEFAULT PRIVILEGES FOR ROLE migration_user IN SCHEMA public
        GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO app_user;
      ALTER DEFAULT PRIVILEGES FOR ROLE migration_user IN SCHEMA public
        GRANT USAGE, SELECT ON SEQUENCES TO app_user;
      SQL
    '';
  };

  # Separate from the host's tunnel. Token-based: public hostnames are set in the
  # Cloudflare dashboard and point to http://localhost:4000 and :4001.
  systemd.services.cloudflared = {
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    startLimitIntervalSec = 0;
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.cloudflared} --no-autoupdate tunnel run --token-file %d/tunnel-token";
      LoadCredential = "tunnel-token";
      Restart = "always";
      RestartSec = 30;
      DynamicUser = true;
    };
  };

  ### Backups

  # The host copies /backup to mediapool (apps-backup in homelab-apps.nix).
  systemd.services.export-backups = {
    description = "Dump the databases to the host";
    startAt = "*-*-* 07:15:00 UTC";
    requires = [ "postgresql.target" ];
    after = [ "postgresql.target" ];
    path = [
      config.services.postgresql.package
      pkgs.gzip
      pkgs.sqlite
      pkgs.util-linux
    ];
    script = ''
      set -o pipefail
      umask 077
      runuser -u postgres -- pg_dump movieswithfriends | gzip > /backup/movieswithfriends.sql.gz.tmp
      mv /backup/movieswithfriends.sql.gz.tmp /backup/movieswithfriends.sql.gz

      db=/var/lib/ironscripture/ironscripture.db
      if [ -e "$db" ]; then
        # As the app's user, so SQLite's side files stay writable for the app.
        runuser -u ironscripture -- sqlite3 "$db" ".backup '$db.bak'"
        mv "$db.bak" /backup/ironscripture.db.tmp
        mv /backup/ironscripture.db.tmp /backup/ironscripture.db
      fi
    '';
    serviceConfig.Type = "oneshot";
  };
  systemd.timers.export-backups.timerConfig.Persistent = true;

  system.stateVersion = "25.11";
}

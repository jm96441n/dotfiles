# Dotfiles

Personal NixOS + Fedora (Wayland) setup, managed with [Nix](https://nixos.org/) + [Home Manager](https://github.com/nix-community/home-manager) flakes.

## Layout

| Path                                        | What                                                                                                                                                |
| ------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `install.sh`                                | Bootstrap: dnf packages, Nix, Home Manager                                                                                                          |
| `install/`                                  | `packages.sh` (dnf repos/packages, Docker, NVIDIA), SSH key + GitHub key helpers                                                                    |
| `flake.nix`, `Makefile`                     | NixOS machines + Home Manager; `make switch` etc.                                                                                                   |
| `machines/`                                 | NixOS configs: `shared.nix`, `home-laptop.nix` (ThinkPad P1 Gen 3), `dev-vm.nix` + `dev-vm.yaml` (Lima on Mac), `desktop-apps.nix` (GUI apps, home-laptop only), `homelab.nix` (ZFS + docker compose media server), `homelab-apps.nix` + `homelab-apps-vm.nix` (microVM for personal apps, homelab only), `work-mac.nix` (macOS, nix-darwin) |
| `secrets/`, `.sops.yaml`                    | sops-encrypted secrets (age); edit with `sops secrets/homelab.yaml`                                                                                 |
| `home/`                                     | Home Manager: `default.nix` (common, every Linux host), `dev.nix`, `desktop.nix` (added per host in `flake.nix`), `programs/` (zsh, git, starship, bat, mako, ssh-agent)                                                      |
| `.config/`                                  | App configs: sway, waybar, wofi, kanshi, ghostty, kitty, tmux, nvim, helix, jj, k9s, ranger                                                         |
| `.config/{opencode,claude,herdr}`           | AI coding agent configs                                                                                                                             |
| `bin/`                                      | Scripts: `dotfiles`, `tmux-sessionizer`, `tmux-cht`, `git-heatmap`, `git-new-branch`, `review`, etc.                                                |
| `git/`                                      | Extra git config                                                                                                                                    |
| `system/`                                   | Shell functions (`.function`); private env files written here at install                                                                            |
| `wallpaper/`, `everforest_colors`           | Theme assets                                                                                                                                        |

## Stack

- **WM**: sway + waybar + wofi + mako + kanshi
- **Shell**: zsh + starship
- **Terminal**: ghostty / kitty + tmux
- **Editor**: neovim (helix also configured)
- **VCS**: git + jujutsu
- **Runtimes**: nix ([home/programs/languages.nix](./home/programs/languages.nix)); per-project versions via flake dev shells + direnv
- **Tools**: see `home.packages` in [home/default.nix](./home/default.nix), [home/dev.nix](./home/dev.nix) and [home/desktop.nix](./home/desktop.nix)

## Install: home-laptop (ThinkPad P1 Gen 3, NixOS)

1. BIOS: leave **Config → Display → Graphics Device** on **Discrete Graphics** (config assumes NVIDIA-only; sway runs with `--unsupported-gpu`).
2. Run the graphical NixOS installer. User `johnmaguire`, any password, disk encryption optional.
3. Reboot, then:
   ```sh
   nix-shell -p git gnumake
   git clone https://github.com/jm96441n/dotfiles.git ~/.dotfiles
   cd ~/.dotfiles && make bootstrap HOST=home-laptop
   ```
4. Reboot. tuigreet starts sway.
5. Commit `machines/home-laptop-hardware.nix`.

## Install: homelab (ThinkStation P520, NixOS)

The ZFS pool `mediapool` (`sda`/`sdb`/`sdc`) is imported as-is; only `nvme0n1` is reinstalled.

**Before wiping Fedora**

- Back up off the NVMe: Docker named volumes (`/var/lib/docker/volumes`), the cloudflared tunnel token (`systemctl cat cloudflared`), anything else in `~` or `/etc` you want.
- `sudo zpool export mediapool`

**Install**

1. Run the graphical NixOS installer onto **`nvme0n1` only**. User `johnmaguire`.
2. Reboot, then:
   ```sh
   nix-shell -p git gnumake
   git clone https://github.com/jm96441n/dotfiles.git ~/.dotfiles
   cd ~/.dotfiles && make bootstrap HOST=homelab
   ```
   If the pool isn't imported after reboot: `sudo zpool import -f mediapool`.
3. Join Tailscale with SSH enabled (sshd is off on this host):
   ```sh
   sudo tailscale up --ssh
   ```
4. Cloudflare tunnel token:
   ```sh
   sudo install -d -m 700 /etc/cloudflared
   sudo install -m 600 /dev/stdin /etc/cloudflared/token <<< '<token>'
   sudo systemctl restart cloudflared
   ```

**Secrets** (`media-stack` can't start until the host can decrypt them)

5. From another machine with your age key, get homelab's sops key over Tailscale SSH:
   ```sh
   ssh homelab sudo nix shell nixpkgs#age -c age-keygen -y /var/lib/sops-nix/key.txt
   ```
6. Add it to `.sops.yaml` (uncomment the `homelab` entries), re-encrypt and commit:
   ```sh
   sops updatekeys secrets/homelab.yaml
   ```
7. On homelab: pull, then `make switch`. Check with `systemctl status media-stack` and `docker ps`.
8. Check GPU transcoding: `docker exec jellyfin nvidia-smi`.

**Back up** `/var/lib/sops-nix/key.txt`. Without it a reinstall needs steps 5–7 again.

## Secrets

- Encrypted with [sops-nix](https://github.com/Mic92/sops-nix) + age. Recipients are in `.sops.yaml`.
- Edit: `sops secrets/homelab.yaml`. After adding a recipient: `sops updatekeys secrets/homelab.yaml`.
- Media stack compose file: `machines/homelab-docker-compose.yaml`. Rebuilding with a changed file runs `docker compose up -d`.

## Apps VM (homelab only)

ironscripture and movieswithfriends run as podman containers in a [microvm.nix](https://github.com/microvm-nix/microvm.nix) guest, next to NATS, Postgres, an OpenTelemetry collector and their own Cloudflare tunnel. `machines/homelab-apps.nix` is the host side (network isolation, secrets, backups), `machines/homelab-apps-vm.nix` the guest.

- **First time**: replace each `REPLACE_ME` with `sops secrets/homelab-apps.yaml`. Create a new tunnel in the Cloudflare dashboard for `apps_tunnel_token`, with public hostnames pointing to `http://localhost:4000` (ironscripture) and `http://localhost:4001` (movieswithfriends). Then `make switch`.
- **Deploys**: push `ghcr.io/jm96441n/<app>:main` (public package); the VM checks for a new image every minute.
- **Log in**: `ssh root@apps-vm` from homelab. Logs: `journalctl -u podman-ironscripture`. VM console: `journalctl -u microvm@apps` on homelab.
- **Network**: the guest reaches the internet only, not homelab, the LAN or the tailnet.
- **Data**: `/var/lib/microvms/apps/var.img`. Daily database dumps are kept for 14 days in `/mediapool/backups/apps`.

## Make targets

```
switch      nixos-rebuild switch for this host
bootstrap   first run on a fresh install (copies hardware config)
home        home-manager switch (non-NixOS)
update      nix flake update
clean       garbage-collect nix
```

## Install: work Mac (macOS, nix-darwin)

GUI apps only — dev work happens in `dev-vm` via Rex.

1. Install [Homebrew](https://brew.sh), then [Nix](https://nixos.org/download) (multi-user).
2. Clone and bootstrap:
   ```sh
   git clone https://github.com/jm96441n/dotfiles.git ~/.dotfiles
   cd ~/.dotfiles
   nix run nix-darwin#darwin-rebuild -- switch --flake .#work-mac
   ```
3. Day to day: `darwin-rebuild switch --flake ~/.dotfiles#work-mac`.

Notes:

- Casks (`machines/work-mac.nix`) are managed with `onActivation.cleanup = "zap"` — any Homebrew cask not listed there gets **uninstalled** on switch.
- Ghostty and OmniWM configs are read-only symlinks; edit the files in this repo, not in-app.
- Caps Lock is remapped to Control; key repeat matches sway (delay 200ms, rate 25).

## Install: dev-vm (Lima on the Mac, NixOS)

Headless NixOS VM where dev work happens; Rex on the Mac connects to it over SSH.

Requires Apple Silicon and macOS 13 or newer. `work-mac` already installs Lima.
This creates a fresh guest; copy any projects, credentials and Docker data you need
from UTM separately. Do not apply this configuration to the old UTM guest.

1. On the Mac:
   ```sh
   cd ~/.dotfiles
   limactl start --yes --name=dev-vm machines/dev-vm.yaml
   limactl shell --workdir=/home/johnmaguire dev-vm
   ```
2. In the guest, keep a separate writable checkout in its Linux home:
   ```sh
   git clone https://github.com/jm96441n/dotfiles.git ~/.dotfiles
   cd ~/.dotfiles
   sudo nixos-rebuild boot --flake .#dev-vm
   exit
   ```
   Use the revision containing the Lima conversion. Do **not** run `make bootstrap`:
   the image's disk layout is already described in `dev-vm-hardware.nix`.
3. On the Mac:
   ```sh
   limactl restart dev-vm
   ```
   Add this near the top of `~/.ssh/config`:
   ```
   Include ~/.lima/dev-vm/ssh.config
   ```
4. Verify: `ssh lima-dev-vm`, then use Rex against
   `ssh://johnmaguire@lima-dev-vm`.

Day to day, run `make switch HOST=dev-vm` from the guest checkout. On the Mac,
use `limactl stop dev-vm` / `limactl start dev-vm` to stop and start it.
The Mac home is mounted read-only at `/mnt/host`; projects and tools live in
the VM's separate `/home/johnmaguire`.
Lima supplies SSH keys, and the template's UID/home match the NixOS user.

After a rebuild, new Codex sessions on `dev-vm` show a daily OpenAI token meter
in the footer. It tracks logged `openai.*` model calls on this VM against 35M
input and 5M output tokens, resetting at midnight UTC. Input includes cache
hits and cache writes. This is a local estimate, not a
server-side usage counter or enforcement mechanism.
Claude Code gets the same meter, with the same budgets, as a status line set in
`/etc/claude-code/managed-settings.json`. It counts unique assistant messages in
`~/.claude/projects` on this VM.

The existing `teleport.test` entry and static route are unchanged; cross-VM
networking still needs updating for Lima.

## Install: work laptop (Fedora, home-manager only)

```sh
sudo dnf upgrade
git clone https://github.com/jm96441n/dotfiles.git ~/.dotfiles
GITHUB_TOKEN=... bash ~/.dotfiles/install.sh
```

Day to day: `make home`. Fedora packages: `sudo dnf upgrade`.

## The `dotfiles` command

```
clean    Clean up caches (nix; dnf on Fedora)
edit     Open dotfiles in $EDITOR
help     This help message
switch   Apply config (nixos-rebuild on NixOS, home-manager on Fedora)
update   Update flake inputs, then switch (dnf first on Fedora)
```

On NixOS, `clean` also deletes old system generations, so you can't roll back to them.

Shell aliases and the `~dot` / `~projects` named directories are in [home/programs/zsh.nix](./home/programs/zsh.nix). Run `aliases` to list every alias in the current shell.

## Credits

The [dotfiles community](https://dotfiles.github.io) and [webpro](https://github.com/webpro/dotfiles).

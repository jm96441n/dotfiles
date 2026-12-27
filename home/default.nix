# Shell, editor, core CLI and AI agent config for every Linux host. flake.nix adds
# ./dev.nix and ./desktop.nix per host.
{
  config,
  pkgs,
  hunk,
  ...
}:
# let
# nixGLWrap =
# pkg:
# pkgs.runCommand "${pkg.name}-nixgl-wrapper" { } ''
# mkdir $out
# ln -s ${pkg}/* $out
# rm $out/bin
# mkdir $out/bin
# for bin in ${pkg}/bin/*; do
# wrapped_bin=$out/bin/$(basename $bin)
# echo "exec ${nixGLPackages.nixGLNvidia}/bin/nixGLNvidia $bin \$@" > $wrapped_bin
# chmod +x $wrapped_bin
# done
# '';
# in

{
  # Home Manager needs a bit of information about you and the paths it should manage
  home.username = "johnmaguire";
  home.homeDirectory = "/home/johnmaguire";

  # This value determines the Home Manager release that your configuration is
  # compatible with
  home.stateVersion = "26.11";

  # Let Home Manager install and manage itself
  programs.home-manager.enable = true;
  targets.genericLinux.enable = true;

  # Ensure XDG directories are properly set
  xdg = {
    enable = true;
    mime.enable = true;
  };

  news.display = "silent";

  # Packages that should be installed to the user profile
  home.packages = with pkgs; [
    acli
    autojump
    ast-grep
    bat
    beads
    bitwarden-cli
    claude-code
    curl
    delta # for git pager
    direnv
    dolt
    eza
    fastfetch
    fd
    ffmpeg
    fzf
    gcc
    gh
    git
    git-extras
    git-lfs
    gnumake
    gnupg
    herdr
    hub
    hunk.packages.${pkgs.stdenv.hostPlatform.system}.default
    htop
    imagemagick
    jq
    jujutsu
    lazygit
    lua5_1
    lua51Packages.luarocks-nix
    mise
    neovim
    nixfmt
    nmap
    opencode
    powertop
    python3
    # TODO: drop override once nixos-unstable includes NixOS/nixpkgs#607165 (cc8568b)
    (ranger.overridePythonAttrs (_: { dontCheckPythonMetadata = true; }))
    ripgrep
    sops
    ssh-to-age
    starship
    strace
    stylua
    tmux
    tree
    (callPackage ../pkgs/terminal-browser.nix { })
    unzip
    vim
    wget
    yq
    openssl
    sqlite
  ];

  imports = [
    ./programs/claude.nix
    ./programs/git.nix
    ./programs/ssh-agent.nix
    ./programs/zsh.nix
    ./programs/bat.nix
    ./programs/starship.nix
  ];

  # Dotfiles as plain files
  home.file = {
    ".tmux.conf".source = ../.config/tmux/.tmux.conf;
    ".tmux.conf.local".source = ../.config/tmux/.tmux.conf.local;
    ".default-gems".source = ../.config/mise/.default-gems;
    ".default-npm-packages".source = ../.config/mise/.default-npm-packages;
    ".default-python-packages".source = ../.config/mise/.default-python-packages;
    ".default-go-packages".source = ../.config/mise/.default-go-packages;
    ".config/mise/config.toml".source = ../.config/mise/mise.toml;
    ".config/helix" = {
      source = ../.config/helix;
      recursive = true;
    };
    ".config/nvim" = {
      source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.dotfiles/.config/nvim";
      recursive = true;
    };
    ".config/ranger" = {
      source = ../.config/ranger;
      recursive = true;
    };
    ".config/opencode" = {
      source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.dotfiles/.config/opencode";
      recursive = true;
    };
    ".config/jj" = {
      source = ../.config/jj;
      recursive = true;
    };
    ".config/herdr/config.toml".source = ../.config/herdr/config.toml;
    # Claude Code: link agents/workflows wholesale, but never ~/.claude itself
    # (it holds credentials, history and per-project memory).
    ".claude/agents".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.dotfiles/.config/claude/agents";
    ".claude/workflows".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.dotfiles/.config/claude/workflows";
    # Claude Code and Rex write to this file, so changes made with /config or
    # /plugin land in the repo (which is public: check the diff before pushing).
    ".claude/settings.json".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.dotfiles/.config/claude/settings.json";
  }
  # Claude Code skills: one symlink per skill dir, since Claude manages
  # ~/.claude/skills/synced itself. New skill dirs must be git-tracked to be seen.
  // pkgs.lib.mapAttrs' (
    name: _:
    pkgs.lib.nameValuePair ".claude/skills/${name}" {
      source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.dotfiles/.config/claude/skills/${name}";
    }
  ) (pkgs.lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../.config/claude/skills));

  # Environment variables
  home.sessionVariables = {
    EDITOR = "nvim";
    ZSH_PATH = "${pkgs.zsh}/bin/zsh";
    SHELL = "${pkgs.zsh}/bin/zsh";
    DOTFILES_DIR = "$HOME/.dotfiles";
    GOLANG_PROTOBUF_REGISTRATION_CONFLICT = "ignore";
  };

  # These are only sourced on login, they are not set when
  # starting a new shell session
  home.sessionPath = [
    "/bin"
    "/usr/bin"
    "/usr/local/bin"
    "$DOTFILES_DIR/bin"
    "$HOME/bin"
    "/sbin"
    "/usr/sbin"
    "/usr/local/sbin"
    "$HOME/hashi/cloud-sre/bin"
    "$HOME/go/bin"
    "$HOME/.local/bin"
    "$HOME/.local/bin/nvim/bin"
    "$HOME/.cargo/bin"
    "$HOME/.opencode/bin"
  ];
}

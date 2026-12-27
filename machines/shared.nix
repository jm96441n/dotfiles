{ pkgs, ... }:
{
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [ "johnmaguire" ];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  nix.optimise.automatic = true;
  nixpkgs.config.allowUnfree = true;

  boot.loader.systemd-boot.enable = true;
  # /boot is under 1G on homelab; cap how many generations keep kernels there.
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.networkmanager.enable = true;
  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";

  users.users.johnmaguire = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [
      "wheel"
      "docker"
      "networkmanager"
      "video"
    ];
    linger = true;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINBQBuuDBQBe7Ef+/CUMlrWwxyoTY7Awe8QRcFb6WXvJ johnmaguire@johnmaguire-macbookpro"
    ];
  };
  security.sudo.wheelNeedsPassword = false;

  programs = {
    zsh.enable = true;
    # Run prebuilt generic-Linux binaries (mason, tree-sitter CLI, npm and PyPI packages).
    nix-ld.enable = true;
  };

  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
  };

  virtualisation.docker.enable = true;

  environment.systemPackages = with pkgs; [
    git
    vim
    curl
  ];

  system.stateVersion = "25.11";
}

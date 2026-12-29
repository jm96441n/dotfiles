{ pkgs, ... }:
{
  imports = [
    ./dev-vm-hardware.nix
  ];

  networking.hostName = "dev";

  services.lima.enable = true;
  users.mutableUsers = true;
  # Match the user created by Lima before the first rebuild.
  users.users.johnmaguire.uid = 1000;

  # Headless: Rex for Mac connects over ssh://johnmaguire@lima-dev-vm
  services.rex.enable = true;
  users.users.johnmaguire.extraGroups = [ "rex" ];
  # nvim runs here, so the rex-navigator companion (ctrl+h/j/k/l) belongs
  # on this side, not the Mac client.
  home-manager.users.johnmaguire = {
    programs.rex.enable = true;
    programs.rex.config = ../.config/rex/init.lua;
    programs.atuin.daemon.enable = true;
  };

  # FIDO2: library, pkg-config, and device access
  environment.systemPackages = with pkgs; [
    libfido2
    pkg-config
  ];
  services.udev.packages = [ pkgs.libfido2 ];

  # Expose headers and .pc files system-wide so cgo and Rust -sys crates find them
  environment.pathsToLink = [
    "/include"
    "/lib/pkgconfig"
  ];

  security.pki.certificateFiles = [
    ../certs/rootCA.pem
  ];

  networking = {
    extraHosts = ''
      192.168.105.7 teleport.test
    '';

    firewall = {
      enable = true;
      allowedTCPPorts = [ 443 ];
    };
  };

  # # shortcut: old cross-VM route retained; update when fixing Teleport networking.
  # networking.interfaces.enp0s1.ipv4.routes = [
  #   {
  #     address = "192.168.105.0";
  #     prefixLength = 24;
  #     via = "192.168.65.1";
  #   }
  # ];

  environment.extraOutputsToInstall = [ "dev" ];

  environment.sessionVariables = {
    PKG_CONFIG_PATH = "/run/current-system/sw/lib/pkgconfig";
    C_INCLUDE_PATH = "/run/current-system/sw/include";
    LIBRARY_PATH = "/run/current-system/sw/lib";
  };
}

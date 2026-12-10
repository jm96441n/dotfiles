{ pkgs, ... }:
{
  imports = [
    ./dev-vm-hardware.nix
  ];

  networking.hostName = "dev";

  # UTM/QEMU guest agent: lets UTM report the VM's IP, clean shutdowns.
  services.qemuGuest.enable = true;

  # Headless: Rex for Mac connects over ssh://johnmaguire@dev
  services.rex.enable = true;
  users.users.johnmaguire.extraGroups = [ "rex" ];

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

  environment.extraOutputsToInstall = [ "dev" ];

  environment.sessionVariables = {
    PKG_CONFIG_PATH = "/run/current-system/sw/lib/pkgconfig";
    C_INCLUDE_PATH = "/run/current-system/sw/include";
    LIBRARY_PATH = "/run/current-system/sw/lib";
  };
}

{ ... }:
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
}

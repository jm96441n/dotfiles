{ pkgs, ... }:
{
  nixpkgs.hostPlatform = "aarch64-darwin";

  # Matches shared.nix; darwin config doesn't import it.
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  system.primaryUser = "johnmaguire";
  users.users.johnmaguire.home = "/Users/johnmaguire";

  homebrew = {
    enable = true;
    # Removes any cask not listed here
    onActivation.cleanup = "zap";
    brews = [
      "colima"
      "docker"
      "gh"
      "lima"
      "mkcert"
      "socket_vmnet"
    ];
    casks = [
      "deezer"
      "ghostty"
      "keymapp"
      "macshot"
      "omniwm"
      "rex-app"
      "raycast"
      "signal"
      "zen"
    ];
  };

  fonts.packages = [ pkgs.nerd-fonts.fira-code ];

  # Match sway's input block: ctrl:nocaps, repeat_delay 200, repeat_rate 25
  system.keyboard = {
    enableKeyMapping = true;
    remapCapsLockToControl = true;
  };

  system.defaults.NSGlobalDomain = {
    InitialKeyRepeat = 13; # units of 15ms
    KeyRepeat = 3;
    "com.apple.swipescrolldirection" = false;
  };

  system.stateVersion = 6;

  environment.systemPackages = [
    (pkgs.writeShellScriptBin "utmctl" ''
      exec /Applications/UTM.app/Contents/MacOS/utmctl "$@"
    '')
  ];
}

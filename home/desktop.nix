# GUI apps, fonts and Wayland session config, for hosts with a screen.
{ config, pkgs, ... }:
{
  imports = [ ./programs/mako.nix ];

  home.packages = with pkgs; [
    # Cursor theme (sway/wlroots fallback is tiny)
    adwaita-icon-theme
    (flameshot.override { enableWlrSupport = true; })
    # ghostty
    grim
    icomoon-feather
    mako
    nerd-fonts.fira-code
    slurp
    vlc
  ];

  fonts.fontconfig.enable = true;

  home.sessionVariables = {
    XCURSOR_THEME = "Adwaita";
    XCURSOR_SIZE = "32";
  };

  xdg.desktopEntries = {
    # ghostty = {
    # name = "Ghostty";
    # genericName = "Terminal Emulator";
    # exec = "ghostty"; # Just use the wrapped version
    # terminal = false;
    # categories = [
    # "System"
    # "TerminalEmulator"
    # ];
    # icon = "utilities-terminal";
    # };
  };

  home.file = {
    ".config/wofi" = {
      source = ../.config/wofi;
      recursive = true;
    };
    ".config/waybar" = {
      source = ../.config/waybar;
      recursive = true;
    };
    ".config/sway" = {
      source = ../.config/sway;
      recursive = true;
    };
    ".config/kitty" = {
      source = ../.config/kitty;
      recursive = true;
    };
    # Nix fills in the zsh path (~/.nix-profile on Fedora, /etc/profiles on NixOS).
    ".config/ghostty/config".text = builtins.readFile ../.config/ghostty/config + ''
      command = ${config.programs.zsh.package}/bin/zsh
    '';
  };

  # Display management
  services.kanshi = {
    enable = true;
    systemdTarget = "graphical-session.target"; # This ensures it waits for the graphical session
    settings = [

      {
        profile = {
          name = "external-dp2";
          outputs = [
            {
              criteria = "DP-2";
              status = "enable";
              mode = "3440x1440";
              position = "0,0";
            }
            {
              criteria = "eDP-1";
              status = "disable";
            }
          ];
        };
      }
      {
        profile = {
          name = "external-dp3";
          outputs = [
            {
              criteria = "DP-3";
              status = "enable";
              mode = "3440x1440";
              position = "0,0";
            }
            {
              criteria = "eDP-1";
              status = "disable";
            }
          ];
        };
      }

      # Profile for when external monitor DP-4 is connected
      {
        profile = {
          name = "external-dp4";
          outputs = [
            {
              criteria = "DP-4";
              status = "enable";
              mode = "3440x1440";
              position = "0,0";
            }
            {
              criteria = "eDP-1";
              status = "disable";
            }
          ];
        };
      }

      {
        profile = {
          name = "external-dp5";
          outputs = [
            {
              criteria = "DP-5";
              status = "enable";
              mode = "3440x1440";
              position = "0,0";
            }
            {
              criteria = "eDP-1";
              status = "disable";
            }
          ];
        };
      }

      {
        profile = {
          name = "external-dp6";
          outputs = [
            {
              criteria = "DP-6";
              status = "enable";
              mode = "3440x1440";
              position = "0,0";
            }
            {
              criteria = "eDP-1";
              status = "disable";
            }
          ];
        };
      }

      {
        profile = {
          name = "wayland-laptop";
          outputs = [
            {
              criteria = "WL-1";
              status = "enable";
              position = "0,0";
            }
          ];
        };
      }

      # Profile for when only laptop screen is available
      {
        profile = {
          name = "laptop-only";
          outputs = [
            {
              criteria = "eDP-1";
              status = "enable";
              position = "0,0";
            }
          ];
        };
      }
    ];
  };

  services.gnome-keyring.enable = true;

  # services.swayidle.enable = true; # Idle management

  xdg.portal.config.common.default = "*";

}

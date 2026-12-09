{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.my.desktop.sway.enable {
    # Ly runs the NixOS session wrapper before Sway has a Wayland socket.
    # Let /etc/sway/config.d/nixos.conf start the graphical session after import.
    services.xserver.displayManager.sessionCommands = ''
      case ":''${XDG_CURRENT_DESKTOP:-}:''${XDG_SESSION_DESKTOP:-}:" in
        *:sway:*) export XDG_CURRENT_DESKTOP="''${XDG_CURRENT_DESKTOP:-sway}:X-NIXOS-SYSTEMD-AWARE" ;;
      esac
    '';
    programs.sway = {
      enable = true;
      # Home Manager supplies the terminals, media controls and screenshot tools.
      extraPackages = with pkgs; [
        swayidle
        swaylock
        wmenu
      ];
    };
    xdg.portal.wlr.settings.screencast = {
      chooser_type = "dmenu";
      chooser_cmd = "${pkgs.wmenu}/bin/wmenu -p 'Select a source to share:' -l 10";
    };
  };
}

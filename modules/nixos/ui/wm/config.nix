{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ./wayland/niri.nix
    ./wayland/sway.nix
  ];

  options.my.desktop = {
    niri.enable = lib.mkEnableOption "Niri Wayland scrollable-tiling compositor";
    sway.enable = lib.mkEnableOption "Sway Wayland tiling compositor";
  };

  config = lib.mkIf (config.my.desktop.niri.enable || config.my.desktop.sway.enable) {
    services.displayManager.ly.enable = true;
    qt.enable = true;
    fonts.fontDir.enable = true;
    xdg.portal = {
      enable = true;
      xdgOpenUsePortal = true;
      config.common.default = [ "gtk" ];
    };
    environment.systemPackages = [ pkgs.xdg-desktop-portal-gtk ];
  };
}

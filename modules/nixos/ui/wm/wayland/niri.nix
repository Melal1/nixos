{
  config,
  lib,
  unstable,
  ...
}:
{
  config = lib.mkIf config.my.desktop.niri.enable {
    programs.niri.enable = true;
    environment.systemPackages = [ unstable.xwayland-satellite ];
  };
}

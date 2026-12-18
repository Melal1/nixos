{ config
, lib
, pkgs
, osConfig
, ...
}:
{
  imports = [
    ../../modules/home/presets/desktop.nix
    ../../modules/home/presets/development.nix
    ../../modules/home/packages/cli.nix
    ../../modules/home/packages/desktop-apps.nix
    ../../modules/home/packages/io.nix
    ../../modules/home/packages/database-clients.nix
    ./home-packages.nix
    ./winapps-vfio/home.nix
  ];

  # buildEnv keeps the priority of the first occurrence of an output.
  home.packages = lib.mkBefore (
    (lib.optional config.my.home.noctalia.enable pkgs.python3) ++ [ pkgs.easyeffects ]
  );

  my.home = {
    wm.sway.enable = lib.mkDefault osConfig.my.desktop.sway.enable;
    noctalia.enable = lib.mkDefault true;
    keyboardTools.enable = lib.mkDefault true;
    bluetoothClient.enable = lib.mkDefault true;
    dev = {
      r = {
        enable = lib.mkDefault true;
        ide = lib.mkDefault true;
      };
      csharp.avalonia.enable = lib.mkDefault true;
      python.science.enable = lib.mkDefault true;
      javascript.enable = lib.mkDefault true;
      go.enable = lib.mkDefault true;
      rust.enable = lib.mkDefault true;
    };
    openrgb.enable = lib.mkDefault true;
    gpu-screen-recorder-ui = {
      enable = osConfig.my.programs.gpu-screen-recorder.enable;
      autostart = lib.mkDefault true;
      replayShortcuts.enable = true;
    };
    winapps = {
      launcher.enable = lib.mkDefault true;
      ramSize = "12G";
      cpuCores = 8;
    };
    obs.gstreamer.enable = lib.mkDefault true;
  };
  # Initial Niri monitor arrangement. nwg-displays can override it in sway/outputs.
  xdg.configFile."sway/host-outputs.conf" = lib.mkIf config.my.home.wm.sway.enable {
    text = ''
      output HDMI-A-1 mode 1920x1080@74.973Hz scale 1 pos 0 176
      output DP-1 mode 2560x1440@179.877Hz scale 1 pos 1920 0
      workspace 1:HDMI-A-1 output HDMI-A-1
      workspace 1:DP-1 output DP-1
    '';
  };

  programs.obs-studio.enable = lib.mkDefault true;
}

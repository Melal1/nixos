{
  config,
  lib,
  pkgs,
  osConfig ? null,
  ...
}:
let
  wm = config.my.home.wm;
  fromSystem = import ../../lib/after-home-packages.nix lib;
  compositors = [
    "niri"
    "sway"
  ];
  hasBattery = osConfig != null && (osConfig.my.hardware.battery.present or false);
in
{
  imports = [
    ./niri
    ./sway
  ];

  options.my.home.wm = lib.genAttrs compositors (name: {
    enable = lib.mkEnableOption "${name} user configuration (requires a host ${name} session)";
    startupCommands = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = "Shell commands contributed by applications to run at ${name} login.";
    };
  });

  config = {
    home.packages = lib.mkIf (wm.niri.enable || wm.sway.enable) (
      fromSystem (
        with pkgs;
        [
          wl-clipboard
          nwg-displays
          gnome-frog
          cliphist
          wireplumber
        ]
        ++ lib.optional hasBattery brightnessctl
      )
    );

    home.file = lib.genAttrs' (lib.filter (name: wm.${name}.enable) compositors) (
      name:
      lib.nameValuePair ".local/bin/${name}-autostart" {
        executable = true;
        text = ''
          #!${pkgs.bash}/bin/bash
          export PATH=${
            lib.makeBinPath [
              pkgs.coreutils
              pkgs.procps
            ]
          }:$PATH
        ''
        + wm.${name}.startupCommands;
      }
    );
  };
}

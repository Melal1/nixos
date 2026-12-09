{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.my.home.skwd;
  suite = inputs.skwd-wall.packages.${pkgs.stdenv.hostPlatform.system};
  modelHome = "${cfg.modelPackage}/share/skwd-lens/models/semantic";
  startupCommands = lib.mkBefore ''
    WALL="$HOME/.local/state/theme/media"
    [ -e "$WALL" ] || WALL="$HOME/.local/state/theme/wallpaper"
    if [ -e "$WALL" ]; then
      (
        # The compositor and daemon start concurrently. Exit code 3 means the
        # control socket is not ready. Other failures belong to the apply itself.
        for attempt in {1..40}; do
          ${suite.default}/bin/skwd-helm apply "$WALL" && exit 0
          status=$?
          if [ "$status" -ne 3 ] || [ "$attempt" -eq 40 ]; then exit "$status"; fi
          sleep 0.25
        done
      ) &
    fi
  '';

in
{
  options.my.home.skwd = {
    enable = lib.mkEnableOption "the Skwd wallpaper suite and graphical-session user daemon";
    modelPackage = lib.mkOption {
      type = lib.types.package;
      default = suite.skwd-lens-model;
      description = "Skwd Lens model pack.";
    };
    extraPackages = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "Extra Skwd backends.";
    };
  };
  config = lib.mkIf cfg.enable {
    my.home.wm = {
      niri = { inherit startupCommands; };
      sway = { inherit startupCommands; };
    };
    home.packages = [
      suite.default
      cfg.modelPackage
    ]
    ++ cfg.extraPackages;
    home.sessionVariables.SKWD_LENS_HOME = modelHome;
    systemd.user.services.skwd-walld = {
      Unit = {
        Description = "skwd-wall control daemon";
        ConditionEnvironment = "WAYLAND_DISPLAY";
        Conflicts = [ "skwd-daemon.service" ];
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${suite.deck}/bin/skwd-walld";
        Restart = "on-failure";
        Environment = [
          "SKWD_LENS_HOME=${modelHome}"
          "PATH=${
            lib.makeBinPath (
              [
                suite.paper
                suite.lens
                pkgs.coreutils
                pkgs.findutils
                pkgs.gnugrep
                pkgs.gnused
                pkgs.systemd
              ]
              ++ cfg.extraPackages
            )
          }"
        ];
      };
      # Ly can reach graphical-session.target before Sway imports its display.
      Install.WantedBy = [
        "graphical-session.target"
      ]
      ++ lib.optional config.my.home.wm.sway.enable "sway-session.target";
    };
  };
}

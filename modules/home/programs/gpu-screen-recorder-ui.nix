{
  config,
  lib,
  unstable,
  osConfig ? null,
  ...
}:
let
  cfg = config.my.home.gpu-screen-recorder-ui;
  startupCommands = lib.mkAfter (
    lib.optionalString cfg.autostart ''
      if ! pgrep -u "$UID" -x gsr-ui > /dev/null; then
        ${unstable.gpu-screen-recorder-ui}/bin/gsr-ui &
      fi
    ''
  );

in
{
  options.my.home.gpu-screen-recorder-ui = {
    enable = lib.mkEnableOption "GPU Screen Recorder frontends";
    autostart = lib.mkEnableOption "the GPU Screen Recorder UI overlay at compositor login";
    replayShortcuts.enable = lib.mkEnableOption "GPU Screen Recorder replay shortcuts in supported compositors";
  };
  config = lib.mkIf cfg.enable {
    my.home.wm = {
      niri = { inherit startupCommands; };
      sway = { inherit startupCommands; };
    };
    assertions = [
      {
        assertion = osConfig == null || (osConfig.programs.gpu-screen-recorder.enable or false);
        message = "GPU Screen Recorder frontends require the NixOS KMS capability wrapper.";
      }
    ];
    home.packages = with unstable; [
      gpu-screen-recorder-gtk
      gpu-screen-recorder-ui
      gpu-screen-recorder-notification
    ];
  };
}

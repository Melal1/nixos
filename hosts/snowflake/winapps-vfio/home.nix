{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  modes = osConfig.my.snowflake.winappsVfio;
  enabled = osConfig.my.virtualisation.winapps.enable && (modes.casual.enable || modes.performance.enable);
  vfioLauncher = pkgs.writeShellApplication {
    name = "winapps-vfio-launcher";
    runtimeInputs = [ pkgs.coreutils pkgs.libnotify pkgs.systemd ];
    text = ''
      if ! systemctl is-active --quiet winapps-vfio.service &&
         ! startup_error=$(/run/wrappers/bin/pkexec --disable-internal-agent ${pkgs.systemd}/bin/systemctl start winapps-vfio.service 2>&1); then
        notify-send --app-name="Windows VM" "Could not start Windows" \
          "$startup_error"
        exit 1
      fi

      shm=/run/winapps-vfio/looking-glass/shm
      spice=/run/winapps-vfio/looking-glass/spice.sock
      for _ in $(seq 1 120); do
        if [[ -e $shm && -S $spice ]]; then
          exec /run/current-system/sw/bin/looking-glass-client
        fi
        sleep 1
      done

      notify-send --app-name="Windows VM" "Windows did not become ready" \
        "The VM started, but Looking Glass shared memory or its SPICE socket did not appear."
      exit 1
    '';
  };
in
{
  options.my.home.winapps.vfioLauncher.enable = lib.mkEnableOption "a desktop launcher for the VFIO Windows VM";

  config = lib.mkMerge [
    { my.home.winapps.vfioLauncher.enable = lib.mkDefault enabled; }
    (lib.mkIf (enabled && config.my.home.winapps.vfioLauncher.enable) {
      home.packages = [ vfioLauncher ];
      xdg.desktopEntries = {
        winapps-vfio = {
          name = "Windows VM (VFIO)";
          genericName = "Windows with GPU passthrough";
          comment = "Start Windows and open it in Looking Glass";
          exec = "${vfioLauncher}/bin/winapps-vfio-launcher";
          icon = "computer";
          terminal = false;
          categories = [ "System" ];
        };
      };
    })
  ];
}

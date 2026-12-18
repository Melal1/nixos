{
  config,
  lib,
  pkgs,
  osConfig ? null,
  ...
}:
let
  cfg = config.my.home;
  recorder = cfg.gpu-screen-recorder-ui;
  hasBattery = osConfig != null && (osConfig.my.hardware.battery.present or false);
  workspace = pkgs.writeScript "sway-workspace" ''
    #!${lib.getExe pkgs.python3}
    import json
    import os
    import subprocess
    import sys

    action, number = sys.argv[1:]
    swaymsg = "${pkgs.sway-unwrapped}/bin/swaymsg"
    workspaces = json.loads(subprocess.check_output([swaymsg, "-rt", "get_workspaces"]))
    output = next(ws["output"] for ws in workspaces if ws["focused"])
    preferred = f"{number}:{output}"
    local = [ws["name"] for ws in workspaces
             if ws["output"] == output and ws["num"] == int(number)]
    # Reuse an existing numbered workspace, including pre-reload names.
    target = preferred if not local or preferred in local else local[0]

    # A moved workspace can still carry its original connector's name.
    elsewhere = {ws["name"] for ws in workspaces if ws["output"] != output}
    suffix = 2
    while target in elsewhere:
        target = f"{preferred}:{suffix}"
        suffix += 1

    command = {
        "focus": "workspace --no-auto-back-and-forth",
        "move": "move --no-auto-back-and-forth container to workspace",
    }[action]
    os.execl(swaymsg, "swaymsg", "-q", f"{command} {json.dumps(target, ensure_ascii=False)}")
  '';
  shortcuts = pkgs.writeShellScript "sway-shortcuts" ''
    cd ${lib.escapeShellArg "${config.xdg.configHome}/sway"} || exit 1
    files=(config applications.conf)
    if [[ -f noctalia.conf ]]; then files+=(noctalia.conf); fi
    ${lib.getExe pkgs.gawk} '
      /^[[:space:]]*bindsym / {
        sub(/^[[:space:]]*bindsym +/, "")
        gsub(/--[a-z-]+ +/, "")
        gsub(/\$mod\+/, "Super+")
        gsub(/\/nix\/store\/[a-z0-9]+-/, "")
        print
      }
    ' "''${files[@]}" | ${lib.getExe pkgs.wmenu} -i -l 16 -p 'Sway shortcuts' >/dev/null
  '';
  screenshot = pkgs.writeShellScript "sway-screenshot" ''
    set -eu
    dir="$HOME/Pictures/Screenshots"
    mkdir -p "$dir"
    exec ${lib.getExe pkgs.sway-contrib.grimshot} savecopy "$1" "$dir/Screenshot_from_$(date '+%Y-%m-%d %H-%M-%S').png"
  '';
in
{
  config = lib.mkIf cfg.wm.sway.enable {
    assertions = [
      {
        assertion = osConfig == null || (osConfig.programs.sway.enable or false);
        message = "Sway user configuration requires the NixOS Sway session.";
      }
    ];
    xdg.configFile = {
      "sway/config".source =
        config.lib.file.mkOutOfStoreSymlink "${cfg.dotfilesDir}/modules/home/programs/wm/sway/session.conf";
      "sway/themes/default.conf".source = ./colors.conf;
      "sway/applications.conf".text = ''
        ${lib.concatMapStringsSep "\n" (n: ''
          bindsym --to-code $mod+${toString n} exec ${workspace} focus ${toString n}
          bindsym --to-code $mod+Shift+${toString n} exec ${workspace} move ${toString n}
        '') (lib.range 1 9)}
        bindsym --to-code $mod+Shift+slash exec ${shortcuts}
        bindsym --to-code $mod+s exec ${lib.getExe pkgs.still} -c '${screenshot} area'
        bindsym --to-code $mod+Shift+s exec ${screenshot} output
        bindsym --to-code $mod+Ctrl+s exec ${screenshot} active
        ${lib.optionalString (config.home.sessionVariables ? BROWSER) ''
          bindsym --to-code $mod+b exec $BROWSER
          bindsym --to-code $mod+Shift+b exec $BROWSER
        ''}
        ${lib.optionalString config.programs.foot.enable "bindsym --to-code $mod+q exec foot"}
        ${lib.optionalString config.programs.kitty.enable "bindsym --to-code $mod+Shift+q exec kitty"}
        ${lib.optionalString (recorder.enable && recorder.replayShortcuts.enable) ''
          bindsym --no-repeat --to-code $mod+F9 exec gsr-ui-cli toggle-replay
          bindsym --no-repeat --to-code $mod+F10 exec gsr-ui-cli replay-save
        ''}
        ${lib.optionalString cfg.media.enable ''
          bindsym --locked XF86AudioPlay exec playerctl play-pause
          bindsym --locked XF86AudioStop exec playerctl stop
          bindsym --locked XF86AudioPrev exec playerctl previous
          bindsym --locked XF86AudioNext exec playerctl next
        ''}
        ${lib.optionalString hasBattery ''
          bindsym --locked XF86MonBrightnessUp exec brightnessctl --class=backlight set +10%
          bindsym --locked XF86MonBrightnessDown exec brightnessctl --class=backlight set 10%-
        ''}
      '';
      "sway/noctalia.conf" = lib.mkIf cfg.noctalia.enable {
        text = ''
          exec noctalia
          bindsym --to-code $mod+r exec noctalia msg panel-toggle launcher
          bindsym --to-code $mod+x exec noctalia msg panel-toggle session
          bindsym --to-code $mod+n exec noctalia msg panel-toggle control-center
          bindsym --to-code $mod+v exec noctalia msg panel-toggle clipboard
          bindsym --to-code $mod+o exec noctalia msg window-switcher
        '';
      };
    };
  };
}

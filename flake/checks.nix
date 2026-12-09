{
  inputs,
  self,
  homeConfigs,
  ...
}:
let
  lib = inputs.nixpkgs.lib;
in
{
  perSystem =
    { config, pkgs, ... }:
    let
      inherit (config) devShells;
      wmHomes = homeConfigs // {
        rusty-alternate-noctalia = homeConfigs."melal@rusty".extendModules {
          modules = [
            {
              my.home.noctalia = {
                enable = true;
                configFile = toString (
                  pkgs.writeText "rusty-noctalia-fixture.toml" "[appearance]\nfont_size = 18\n"
                );
              };
            }
          ];
        };
        disabled-applications = homeConfigs."melal@snowflake".extendModules {
          modules = [
            {
              programs.kitty.enable = false;
              programs.foot.enable = false;
              my.home.media.enable = false;
              my.home.noctalia.enable = lib.mkForce false;
              my.home.skwd.enable = false;
            }
          ];
        };
      };
    in
    {
      checks = {
        font-matching = import ../tests/font-matching.nix {
          inherit pkgs;
          host = self.nixosConfigurations.snowflake;
        };

        home-composition = pkgs.writeText "home-composition-check" (
          builtins.toJSON (import ../tests/home-composition.nix { inherit self inputs; })
        );

        module-evaluation =
          let
            results = import ../tests/module-evaluation.nix { inherit self inputs; };
          in
          pkgs.writeText "module-evaluation-check" (builtins.toJSON results);

        profile-priority = import ../tests/profile-priority.nix {
          inherit pkgs;
          home = homeConfigs."melal@snowflake";
        };

        shell-hooks = pkgs.runCommand "shell-hooks-check" { nativeBuildInputs = [ pkgs.bash ]; } (
          lib.concatStringsSep "\n" (
            lib.mapAttrsToList (
              name: shell:
              let
                # Syntax checking only needs the text, not the packages referenced by the hook.
                hook = pkgs.writeText "${name}-shell-hook.sh" (
                  builtins.unsafeDiscardStringContext (shell.shellHook or "")
                );
              in
              "bash -n ${hook}"
            ) devShells
          )
          + "\ntouch \"$out\"\n"
        );

        user-scripts =
          pkgs.runCommand "user-scripts-check"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.fish
              ];
            }
            ''
              ${lib.concatMapStringsSep "\n" (
                homeName:
                let
                  cfg = homeConfigs.${homeName}.config;
                in
                ''
                  fish --no-execute ${
                    pkgs.writeText "${homeName}-fish.fish" (
                      builtins.unsafeDiscardStringContext (
                        cfg.programs.fish.shellInit + "\n" + cfg.programs.fish.interactiveShellInit
                      )
                    )
                  }
                  ${lib.concatMapStringsSep "\n"
                    (
                      name:
                      lib.optionalString (cfg.home.file ? ${name}) ''
                        bash -n ${
                          pkgs.writeText "${homeName}-${builtins.baseNameOf name}.sh" (
                            builtins.unsafeDiscardStringContext cfg.home.file.${name}.text
                          )
                        }
                      ''
                    )
                    [
                      ".local/bin/niri-autostart"
                      ".local/bin/sway-autostart"
                      ".local/bin/mpv-mix"
                    ]
                  }
                ''
              ) (builtins.attrNames homeConfigs)}
              for script in ${../modules/home/scripts}/*.sh ${../modules/home/programs/ncmpcpp/thumbnail.sh}; do
                bash -n "$script"
              done
              touch "$out"
            '';

        niri-config = pkgs.runCommand "niri-config-check" { nativeBuildInputs = [ pkgs.niri ]; } ''
          mkdir -p niri
          cp ${../modules/home/programs/wm/niri/session.kdl} niri/config.kdl
          cp ${../modules/home/programs/wm/niri/themes/default.kdl} niri/default.kdl
          ${lib.concatMapStringsSep "\n" (
            homeName:
            lib.optionalString wmHomes.${homeName}.config.my.home.wm.niri.enable ''
              cp --remove-destination ${
                pkgs.writeText "${homeName}-browser.kdl"
                  wmHomes.${homeName}.config.xdg.configFile."niri/browser.kdl".text
              } niri/browser.kdl
              cp --remove-destination ${
                pkgs.writeText "${homeName}-applications.kdl"
                  wmHomes.${homeName}.config.xdg.configFile."niri/applications.kdl".text
              } niri/applications.kdl
              ${lib.optionalString wmHomes.${homeName}.config.my.home.noctalia.enable ''
                cp ${../modules/home/programs/noctalia/niri.kdl} niri/noctalia.kdl
              ''}
              niri validate --config niri/config.kdl
              rm -f niri/noctalia.kdl
            ''
          ) (builtins.attrNames wmHomes)}
          touch "$out"
        '';

        sway-config =
          pkgs.runCommand "sway-config-check" { nativeBuildInputs = [ pkgs.sway-unwrapped ]; }
            ''
              export XDG_RUNTIME_DIR="$TMPDIR/runtime" WLR_BACKENDS=headless WLR_RENDERER=pixman
              mkdir -m 700 "$XDG_RUNTIME_DIR"
              ${lib.concatMapStringsSep "\n" (
                homeName:
                let
                  cfg = wmHomes.${homeName}.config;
                  files = cfg.xdg.configFile;
                in
                lib.optionalString cfg.my.home.wm.sway.enable ''
                  mkdir -p "${homeName}/themes"
                  cp ${../modules/home/programs/wm/sway/session.conf} "${homeName}/config"
                  cp ${files."sway/themes/default.conf".source} "${homeName}/themes/default.conf"
                  cp ${files."sway/applications.conf".source} "${homeName}/applications.conf"
                  ${lib.optionalString (files ? "sway/noctalia.conf") ''
                    cp ${files."sway/noctalia.conf".source} "${homeName}/noctalia.conf"
                  ''}
                  ${lib.optionalString (files ? "sway/host-outputs.conf") ''
                    cp ${files."sway/host-outputs.conf".source} "${homeName}/host-outputs.conf"
                  ''}
                  sway --validate -c "$PWD/${homeName}/config" 2>validation.log || { cat validation.log; exit 1; }
                  # Sway can report errors in included fragments without failing its parent config.
                  if grep -Ei 'Error on line|Error\(s\) loading config|Overwriting binding' validation.log; then
                    exit 1
                  fi
                ''
              ) (builtins.attrNames wmHomes)}
              touch "$out"
            '';

        theme-switch =
          pkgs.runCommand "theme-switch-check"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.coreutils
                pkgs.findutils
                (import ../modules/home/scripts/theme-switch.nix { inherit pkgs; })
              ];
            }
            ''
              bash ${../tests/theme-switch.sh}
              touch "$out"
            '';

        assets-setup =
          pkgs.runCommand "assets-setup-check"
            {
              nativeBuildInputs = [
                pkgs.bash
                pkgs.git
                pkgs.coreutils
                (import ../modules/home/scripts/assets-setup.nix {
                  inherit pkgs;
                  dotfilesDir = self;
                })
              ];
            }
            ''
              bash ${../tests/assets-setup.sh}
              touch "$out"
            '';

        formatting = config.treefmt.build.check self;

        deadnix =
          pkgs.runCommand "deadnix-check"
            {
              nativeBuildInputs = [ pkgs.deadnix ];
            }
            ''
              deadnix --fail --no-lambda-pattern-names ${self}
              touch "$out"
            '';

        statix =
          pkgs.runCommand "statix-check"
            {
              nativeBuildInputs = [ pkgs.statix ];
            }
            ''
              statix check --config ${self}/statix.toml ${self}
              touch "$out"
            '';
      }
      // lib.mapAttrs' (
        name: home:
        let
          # Build checks on any CPU; evaluation tests retain the real host flags.
          portableHome = home.extendModules {
            modules = [ { my.home.noctalia.optimize_for_arch = lib.mkForce false; } ];
          };
        in
        lib.nameValuePair "home-${name}" portableHome.activationPackage
      ) homeConfigs;
    };
}

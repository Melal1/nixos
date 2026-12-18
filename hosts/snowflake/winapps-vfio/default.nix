{
  config,
  lib,
  pkgs,
  ...
}:
let
  user = config.users.users.melal;
  cfg = config.my.snowflake.winappsVfio;
  enabledModes = lib.filterAttrs (mode: _: cfg.${lib.toLower mode}.enable) modeConfig;
  # Match the B8-rc1 Windows IDD. Both pinned nixpkgs branches still ship B7.
  lookingGlassClient = pkgs.looking-glass-client.overrideAttrs (old: rec {
    version = "B8-rc1";
    src = pkgs.fetchurl {
      name = "looking-glass-${version}.tar.gz";
      url = "https://looking-glass.io/artifact/${version}/source";
      hash = "sha256-iCCnfBpo+CO+DBnbzdscOj5qCKOIkl2oFwNmW355+XE=";
    };
    # The release tarball includes VERSION, NanoSVG and the other submodules.
    sourceRoot = "looking-glass-${version}/client";
    patches = [ ];
    postUnpack = "";
    postInstall = "";
    # B8 uses libdw and libunwind for backtraces and bundles its own NanoSVG.
    buildInputs = lib.subtractLists [ pkgs.libbfd pkgs.nanosvg ] old.buildInputs ++ [
      pkgs.fuse3
      pkgs.libunwind
      pkgs.elfutils
      pkgs.libxfixes
      pkgs.gmp
    ];
  });
  # This changes grouping in Linux without adding hardware DMA isolation.
  acsOverride = "pcie_acs_override=downstream,multifunction";
  vfioModules = [
    "vfio_pci"
    "vfio_iommu_type1"
  ];
  modeConfig = rec {
    Performance = {
      label = "RX 6700";
      hostGpu = Casual.gpu;
      # Lower PCIEX4 slot, behind the B550 chipset and the card's PCIe switch.
      gpu = "0000:06:00.0";
      audio = "0000:06:00.1";
      gpuId = "73df";
      audioId = "ab28";
      bootVga = true;
      useAcsOverride = true;
    };
    Casual = {
      label = "RX 550";
      hostGpu = Performance.gpu;
      # Upper PCIEX16 slot, connected directly to the CPU.
      gpu = "0000:08:00.0";
      audio = "0000:08:00.1";
      gpuId = "699f";
      audioId = "aae0";
      bootVga = false;
      useAcsOverride = false;
    };
  };
  makeSpecialisation =
    mode: settings:
    let
      name = "winapps-vfio-${lib.toLower mode}";
      vfioIds = "vfio-pci.ids=1002:${settings.gpuId},1002:${settings.audioId}";
      override =
        splitGroups:
        pkgs.writeText "${name}-compose.json" (
          builtins.toJSON {
            volumes.data = {
              name = "winapps_data";
              external = true;
            };
            services.windows = {
              volumes = [ "/run/winapps-vfio/looking-glass:/run/looking-glass" ];
              devices = [
                "/dev/vfio/vfio"
                "/dev/vfio/\${GPU_GROUP}"
              ]
              ++ lib.optional splitGroups "/dev/vfio/\${AUDIO_GROUP}";
              ulimits.memlock = {
                soft = -1;
                hard = -1;
              };
              environment = {
                DISPLAY = "web";
                VGA = "virtio";
                GPU = "N";
                WEB = "Y";
                MOUSE = "virtio-mouse-pci";
                AUDIO = "N";
                ARGUMENTS = lib.concatStringsSep " " [
                  "-device pcie-root-port,id=radeon-port,bus=pcie.0,chassis=21"
                  "-device vfio-pci,host=${settings.gpu},bus=radeon-port,addr=0x0.0,multifunction=on"
                  "-device vfio-pci,host=${settings.audio},bus=radeon-port,addr=0x0.1"
                  "-object memory-backend-file,id=lg,share=on,mem-path=/run/looking-glass/shm,size=128M"
                  "-device ivshmem-plain,memdev=lg,bus=pcie.0"
                  "-spice unix=on,addr=/run/looking-glass/spice.sock,disable-ticketing=on"
                  "-device virtio-keyboard-pci"
                  "-audiodev spice,id=lg-audio"
                  "-device ich9-intel-hda,id=lg-hda"
                  "-device hda-duplex,bus=lg-hda.0,audiodev=lg-audio"
                ];
              };
            };
          }
        );
      control = pkgs.writeShellScript name ''
        host_gpu=${lib.escapeShellArg settings.hostGpu}
        gpu=${lib.escapeShellArg settings.gpu}
        audio=${lib.escapeShellArg settings.audio}
        gpu_id=0x${settings.gpuId}
        audio_id=0x${settings.audioId}
        vm_user=melal
        vm_home=${lib.escapeShellArg user.home}
        split_groups_override=${override true}
        shared_group_override=${override false}
        ${builtins.readFile ./winapps-vfio.sh}
      '';
    in
    lib.nameValuePair name {
      configuration = {
        boot.loader.grub.configurationName = "WinApps ${mode} (Windows ${settings.label})";
        boot.kernelParams = [
          vfioIds
        ]
        ++ lib.optional settings.useAcsOverride acsOverride
        # Keep the firmware framebuffer off the RX 6700 when it belongs to Windows.
        ++ lib.optional settings.bootVga "initcall_blacklist=sysfb_init";
        # NixOS sorts kernelModules alphabetically. Load VFIO from an earlier file.
        boot.initrd.availableKernelModules = vfioModules;
        boot.initrd.systemd.contents."/etc/modules-load.d/00-winapps-vfio.conf".text =
          lib.concatLines vfioModules;
        # udev can request the native drivers concurrently with modules-load.
        boot.extraModprobeConfig = ''
          softdep amdgpu pre: vfio-pci
          softdep snd_hda_intel pre: vfio-pci
          options vfio-pci disable_idle_d3=1
        '';

        systemd.services.winapps-vfio = {
          description = "WinApps ${mode} mode with the ${settings.label}";
          unitConfig.AssertKernelCommandLine = [
            vfioIds
            (if settings.useAcsOverride then acsOverride else "!pcie_acs_override")
          ];
          after = [ "systemd-logind.service" ];
          restartIfChanged = false;
          path = [
            pkgs.acl
            pkgs.podman-compose
            pkgs.util-linux
            config.virtualisation.podman.package
          ];
          serviceConfig = {
            Type = "exec";
            RuntimeDirectory = "winapps-vfio";
            LimitMEMLOCK = "infinity";
            TimeoutStartSec = 60;
            TimeoutStopSec = 150;
            KillMode = "mixed";
            ExecStartPre = "${control} prepare";
            ExecStart = "${control} start";
            ExecStop = "${control} stop";
            ExecStopPost = "${control} restore";
          };
        };
      };
    };
in
{
  options.my.snowflake.winappsVfio = {
    casual.enable = lib.mkEnableOption "Snowflake WinApps passthrough with the RX 550";
    performance.enable = lib.mkEnableOption "Snowflake WinApps passthrough with the RX 6700";
  };

  config = lib.mkIf (config.my.virtualisation.winapps.enable && enabledModes != { }) {
    specialisation = lib.mapAttrs' makeSpecialisation enabledModes;
    environment.systemPackages = [ lookingGlassClient ];
    environment.etc."looking-glass-client.ini".text = ''
      [lgmp]
      shmDevice=/run/winapps-vfio/looking-glass/shm

      [spice]
      host=/run/winapps-vfio/looking-glass/spice.sock
      port=0
    '';
  };
}

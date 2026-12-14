{ mkNixOSHost }:
let
  fernando = import ../users/polaris-fernando.nix;
in
mkNixOSHost {
  hostName = "polaris";
  primaryUser = fernando;
  users = [ fernando ];

  extraModules = [
    ./polaris-disk.nix
    ./polaris-fans.nix

    # Host specifics; hardware config is generated at install time
    # (nixos-generate-config) and picked up when present — pathExists is
    # false while the file is missing/untracked, so eval works either way.
  ]
  ++ (if builtins.pathExists ./polaris-hardware.nix then [ ./polaris-hardware.nix ] else [ ])
  ++ [
    (
      { config, pkgs, ... }:
      {
        boot = {
          # RTL8922AE WiFi does not probe on the default 6.18 kernel (no wifi
          # device at all; the 7.1.x install ISO worked). Track latest until
          # the default catches up. Known tension: Blackwell suspend-to-idle
          # hangs on the newest kernels — if that hits, weigh WiFi vs suspend.
          kernelPackages = pkgs.linuxPackages_latest;

          # RTL8922AE power saving causes 70 ms latency spikes to the router
          # and repeated "failed to update RXBD info: -11" in the kernel log.
          # Desktop, so no battery to save: keep the radio and PCIe link awake.
          # Never add disable_clkreq=y: on kernel 7.3 it hangs the whole box on
          # suspend, power button included.
          extraModprobeConfig = ''
            options rtw89_core disable_ps_mode=y
            options rtw89_pci disable_aspm_l1=y disable_aspm_l1ss=y
          '';
        };
        modules.system = {
          # Windows 11 on the other disk; `boot-windows` reboots into it.
          boot.windows.enable = true;

          # wlp9s0, the RTL8922AE: `wake polaris` from a LAN peer (suspend only).
          wake-on-lan.mac = "f8:3d:c6:c2:b2:16";
        };

        # altair's Nalum logs in here as nalum and runs its coding agents
        # as nalum, on fernando's Limi build, reaching altair's hub. It or
        # fernando can put polaris to sleep over ssh with no password:
        # `ssh polaris systemctl suspend`, then `wake polaris` (Limi's
        # nixosModules.limi-nalum).
        services.limi-nalum = {
          enable = true;
          sshKeys = import ../../keys/nalum-altair.nix;
          agents = {
            enable = true;
            profileFrom = "fernando";
            hub = "altair";
            hubHostKey = import ../../keys/host-altair.nix;
          };
          power = {
            enable = true;
            users = [ "fernando" ];
          };
        };
        networking.networkmanager.wifi.powersave = false;

        # The RTL8922AE firmware (0.35.80.3) sometimes hangs while arming
        # WoWLAN on suspend ("failed to suspend for wow -1"); that wake is
        # lost and WiFi stays dead after resume until the driver reloads
        # (lwfinger/rtw89#408, no upstream fix). Reload it on every resume.
        # Then restart timesyncd: the clock resumes where it stopped (see
        # pm_trace below) and timesyncd does not notice until its next poll;
        # a fresh start syncs as soon as the WiFi is back.
        powerManagement.resumeCommands = ''
          ${pkgs.kmod}/bin/modprobe -r rtw89_8922ae
          ${pkgs.kmod}/bin/modprobe rtw89_8922ae
          ${config.systemd.package}/bin/systemctl --no-block restart systemd-timesyncd.service
        '';

        # Windows (separate disk) keeps the RTC in localtime; adjusting here
        # avoids registry surgery on the Windows side. The timezone must be
        # the real one for that to work: under UTC every boot started 3 h
        # behind until NTP caught up.
        time.hardwareClockInLocalTime = true;
        time.timeZone = "America/Sao_Paulo";

        # The kernel's 11-minute RTC sync only runs for a UTC RTC, so a
        # local-time one is never written back: once wrong (pm_trace below)
        # every boot starts from garbage until NTP steps it. Do what distros
        # did for local-time RTCs: write the system time to it once NTP has
        # synced, and again at shutdown/reboot. NixOS ships no wait-sync
        # unit, so time-sync.target was reached before any sync: enable it.
        # --noadjfile: /etc/adjtime is a read-only store file.
        systemd = {
          additionalUpstreamSystemUnits = [ "systemd-time-wait-sync.service" ];
          services.systemd-time-wait-sync.wantedBy = [ "sysinit.target" ];
          services.rtc-from-ntp = {
            description = "Write the NTP-synced time to the local-time RTC";
            wantedBy = [ "time-sync.target" ];
            after = [ "time-sync.target" ];
            serviceConfig = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${pkgs.util-linux}/bin/hwclock --systohc --localtime --noadjfile";
              ExecStop = "${pkgs.util-linux}/bin/hwclock --systohc --localtime --noadjfile";
            };
          };
        };

        # Suspend sometimes hangs for good (black screen, hard reset) and the
        # journal loses the tail, so the culprit device is unknown. pm_trace
        # stores the last device suspended/resumed in the RTC; after a hang,
        # reset within ~3 min and `journalctl -k -b | grep -i 'hash matches'`
        # names it. Cost: while the hash is in the RTC the kernel cannot
        # count the time asleep, so the clock resumes where it stopped until
        # timesyncd resyncs. Remove once the culprit is found.
        systemd.tmpfiles.rules = [ "w /sys/power/pm_trace - - - - 1" ];

        # CUDA cache (ollama-cuda; cache.nixos.org never has unfree CUDA).
        # Always on, not set by the ollama module: a module's nix.settings
        # only reach nix.conf after a successful switch, and enabling ollama
        # without the cache already present compiles CUDA from source. The
        # flake nixConfig copy does not help under a non-interactive sudo
        # rebuild, where untrusted flake settings are silently ignored.
        nix.settings = {
          substituters = [ "https://cache.nixos-cuda.org" ];
          trusted-public-keys = [ "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M=" ];
        };
      }
    )
  ];
}

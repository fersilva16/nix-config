# wake-on-lan — wake a sleeping fleet peer from another machine on the LAN.
#
# A host that sets `mac` keeps its WiFi listening for a magic packet while
# suspended and advertises that MAC to the fleet (modules/system/fleet.nix).
# Every host gets `wake <peer>` for the peers that advertise one.
#
# WiFi only (polaris: RTL8922AE), so this wakes from suspend, never from
# power-off: wake-on-WLAN needs the card associated, and a powered-off card
# is not. NetworkManager arms it on the phy each time a connection comes up;
# 8 is its magic-packet flag (NM_SETTING_WIRELESS_WAKE_ON_WLAN_MAGIC). The
# board must also keep the card powered in sleep: ErP off, wake by PCI-E on.
#
# The packet is a LAN broadcast, so the sender has to be on the home LAN;
# it does not cross the tailnet.
#
# `wake <peer>` then waits, under one deadline (`--timeout`, 5 min), until
# the peer is usable, checking in order: it answers ping, BatchMode ssh
# works, and (when `limi` is on PATH) the hub shows it attached. It prints
# each check as it passes, or exits 1 naming the one that ran out of time
# and what it last saw. An awake peer passes in seconds, so `wake` doubles
# as a health check. `--no-wait` only sends the packet.
{
  mkSystemModule,
  forPlatform,
  fleetPeers,
  lib,
  pkgs,
  ...
}:
let
  wakeable = lib.filterAttrs (_: peer: peer ? wakeOnLan) fleetPeers;

  wake = pkgs.writeShellApplication {
    name = "wake";
    # ping, ssh and limi come from the caller's PATH: the system's setuid
    # ping, and the ssh whose config and agent reach the peer.
    runtimeInputs = [
      pkgs.wakeonlan
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      usage() {
        echo "usage: wake [--no-wait] [--timeout SECONDS] ${lib.concatStringsSep "|" (lib.attrNames wakeable)}" >&2
        exit 2
      }

      wait=1 timeout=300 host=
      while [ $# -gt 0 ]; do
        case "$1" in
          --no-wait) wait=0 ;;
          --timeout)
            [ $# -ge 2 ] || usage
            timeout=$2
            shift
            ;;
          -*) usage ;;
          *)
            [ -z "$host" ] || usage
            host=$1
            ;;
        esac
        shift
      done
      case "$timeout" in "" | *[!0-9]*) usage ;; esac

      case "$host" in
      ${lib.concatStrings (
        lib.mapAttrsToList (name: peer: ''
          ${name}) mac=${peer.wakeOnLan} ;;
        '') wakeable
      )}
        *) usage ;;
      esac

      wakeonlan "$mac"
      [ "$wait" = 1 ] || exit 0

      start=$(date +%s)
      deadline=$((start + timeout))
      packet=$start
      seen=

      # The seconds an attempt may take: what is left before the deadline,
      # at least 1 so the last attempt still runs, at most $1.
      budget() {
        local left=$((deadline - $(date +%s)))
        if [ "$left" -lt 1 ]; then left=1; fi
        if [ "$left" -gt "$1" ]; then left=$1; fi
        echo "$left"
      }

      remote() {
        timeout "$(budget 20)" ssh -n -o BatchMode=yes -o ConnectTimeout=10 "$host" "$@"
      }

      network() {
        timeout "$(budget 5)" ping -c 1 "$host" >/dev/null 2>&1 && return
        seen="$host does not answer ping"
        return 1
      }

      ssh_works() {
        local out
        out=$(remote true 2>&1) && return
        out=$(tail -n 1 <<<"$out")
        seen="ssh $host: ''${out:-timed out}"
        return 1
      }

      attached() {
        local status line
        if ! status=$(timeout "$(budget 15)" limi host status 2>&1); then
          seen="limi host status failed: $(tail -n 1 <<<"$status")"
          return 1
        fi
        line=$(grep "^$host: " <<<"$status" || true)
        case "$line" in
          "$host: attached"*) return ;;
          "") seen="the hub does not list $host" ;;
          *) seen=$line ;;
        esac
        return 1
      }

      # TEMPORARY (2026-12-14): polaris's BIOS clock is wrong (it reads
      # 2016), so after a wake its clock lags until NTP steps it and the hub
      # shows it not attached meanwhile. A limi timeout prints the offset so
      # the caller sees why. Remove this hint once the BIOS clock is fixed.
      clock_hint() {
        local before theirs after offset
        before=$(date +%s)
        theirs=$(remote date +%s 2>/dev/null) || return 0
        after=$(date +%s)
        case "$theirs" in "" | *[!0-9]*) return 0 ;; esac
        offset=$((theirs - (before + after) / 2))
        if [ "$offset" -lt 0 ]; then
          echo "hint: $host's clock is $((-offset)) s behind this machine's" >&2
        else
          echo "hint: $host's clock is $offset s ahead of this machine's" >&2
        fi
      }

      check() {
        local name=$1 began now
        began=$(date +%s)
        until "$2"; do
          now=$(date +%s)
          if [ "$now" -ge "$deadline" ]; then
            echo "wake: $host not ready after $((now - start))s, $name: $seen" >&2
            if [ "$name" = limi ]; then clock_hint; fi
            exit 1
          fi
          # One packet is sometimes not enough; resend while the host is down.
          if [ "$name" = network ] && [ $((now - packet)) -ge 30 ]; then
            wakeonlan "$mac" >/dev/null
            packet=$now
          fi
          sleep 2
        done
        echo "$name: ok in $(($(date +%s) - began))s"
      }

      check network network
      check ssh ssh_works
      if command -v limi >/dev/null; then
        check limi attached
      else
        echo "limi: skipped, limi is not on PATH"
      fi
      echo "$host is ready in $(($(date +%s) - start))s"
    '';
  };
in
mkSystemModule {
  name = "wake-on-lan";

  extraOptions = {
    mac = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "This host's WiFi MAC; set it to make the host wakeable over the LAN.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = wake;
      description = "The `wake <peer>` command, for services that wake a peer before reaching it.";
    };
  };

  config =
    { cfg, ... }:
    lib.mkMerge [
      { environment.systemPackages = lib.optional (wakeable != { }) wake; }
      (lib.mkIf (cfg.mac != null) (
        {
          fleet.wakeOnLan = cfg.mac;
        }
        // forPlatform {
          linux.networking.networkmanager.settings.connection."wifi.wake-on-wlan" = 8;
        }
      ))
    ];
}

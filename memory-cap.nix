# `memoryCap` — runs a command under the host's memory cap, for the commit hook's nix-unit runners
# and consumer hooks. A git commit is not a command an author thinks of as an evaluation, so it is
# the one evaluation no caller wraps: the cap is held HERE, by construction, rather than by every
# author remembering to run `git commit` under `systemd-run`.
#
# `{ pkgs, name, memoryMax ? "12G", swapMax ? "2G" }` -> a script: `memory-cap <cmd> [args…]`.
#
# Ancestor-aware + standalone fallback + fail-closed:
#   Darwin                           keeps the silent exec omission (nix-config 4f102971): no cap,
#                                    no substitute, execs as is.
#   Linux, verified capped ancestor  reads `/proc/self/cgroup` (unified hierarchy `0::`) mapped
#                                    through `/proc/self/mountinfo` (`cgroup2` mount root + point)
#                                    and walks the inclusive ancestor chain up to the mount point.
#                                    Reuses containment in place ONLY when the chain proves BOTH a
#                                    finite effective `memory.max <= memoryMax` AND a finite
#                                    effective `memory.swap.max <= swapMax`. Preserves the outer
#                                    scope's aggregate budget and opens zero inner scopes.
#   Linux, standalone scope          when no capped ancestor is verified, probes `systemd-run` with
#                                    the run's full flag set (`--expand-environment=no`, `MemoryMax`,
#                                    `MemorySwapMax`) and launches the payload in a standalone scope
#                                    through `inScope`, which re-verifies cgroup v2 containment from
#                                    INSIDE the launched scope before exec'ing `<cmd>`.
#   Linux, unverifiable (fail-closed) any missing `systemd-run`, failed probe, failed in-scope
#                                    containment check, or invalid `memoryMax`/`swapMax` refuses
#                                    with rc 125, the exact stderr line
#                                    `gen-harness: memory cap unavailable; refusing to run command`,
#                                    and a second stderr line naming the cause. No uncapped fallback.
#
# Size parsing: a strict fail-closed subset of systemd's size grammar — integer with base-1024 byte
# suffix (`B`, `K`, `M`, `G`, `T`, `P`, `E`) or raw integer bytes (`memoryMax` > 0; `swapMax` >= 0);
# fractions (`1.5G`), whitespace, percentages (`50%`), `infinity`, and `15E` refuse.
#
# Containment verification: no environment variable or CLI argument may assert containment under
# honest failures — the wrapper verifies cgroup v2 limits directly from `/proc/self/cgroup` and
# `/proc/self/mountinfo` and refuses with rc 125 on every honest-failure case. The launcher
# (`systemd-run`) and shell environment are trusted against deliberate forgery (deliberate forgery
# of `PATH` `systemd-run` or `BASH_ENV` is outside the honest-user contract).
#
# Once containment is established, payload arguments and exit status are preserved; a kill at the
# cap (exit 137) is named on stderr and returned unchanged.
{
  pkgs,
  name,
  memoryMax ? "12G",
  swapMax ? "2G",
}:
let
  inherit (pkgs) lib;
  memArg = lib.escapeShellArg memoryMax;
  swapArg = lib.escapeShellArg swapMax;

  # Pure-bash cgroup v2 verification and size parser shared by both the outer wrapper and the
  # in-scope verifier. Uses zero external binaries on PATH and reads no env/arg containment flags.
  commonLib = ''
    refuse() {
      printf 'gen-harness: memory cap unavailable; refusing to run command\n' >&2
      printf 'gen-harness: cause: %s\n' "$1" >&2
      exit 125
    }

    # Exact unsigned decimal integer comparison `a <= b` without 64-bit signed wrap.
    uint_le() {
      local LC_ALL=C a=$1 b=$2
      case "$a" in ""|*[!0-9]*) return 1 ;; esac
      case "$b" in ""|*[!0-9]*) return 1 ;; esac
      while [ "''${#a}" -gt 1 ] && [ "''${a#0}" != "$a" ]; do a=''${a#0}; done
      while [ "''${#b}" -gt 1 ] && [ "''${b#0}" != "$b" ]; do b=''${b#0}; done
      if [ "''${#a}" -lt "''${#b}" ]; then return 0; fi
      if [ "''${#a}" -gt "''${#b}" ]; then return 1; fi
      [[ "$a" < "$b" || "$a" == "$b" ]]
    }

    # Parses a strict fail-closed subset of systemd's size grammar: integer with `B`, `K`, `M`,
    # `G`, `T`, `P`, `E` (base-1024) or raw integer bytes into PARSED_BYTES. Fractions (`1.5G`),
    # whitespace, percentages (`50%`), `infinity`, `15E`, and non-systemd suffixes (e.g. `7Mi`)
    # refuse. `allow_zero=0` requires > 0 (MemoryMax); `allow_zero=1` allows 0 (MemorySwapMax).
    parse_bytes() {
      local LC_ALL=C s=$1 allow_zero=$2 num unit mult max_n
      [ -n "$s" ] || return 1
      case "$s" in
        *B) num=''${s%B}; mult=1 ;;
        *K) num=''${s%K}; mult=1024 ;;
        *M) num=''${s%M}; mult=1048576 ;;
        *G) num=''${s%G}; mult=1073741824 ;;
        *T) num=''${s%T}; mult=1099511627776 ;;
        *P) num=''${s%P}; mult=1125899906842624 ;;
        *E) num=''${s%E}; mult=1152921504606846976 ;;
        *)  num=$s;      mult=1 ;;
      esac
      case "$num" in
        ""|*[!0-9]*) return 1 ;;
      esac
      while [ "''${#num}" -gt 1 ] && [ "''${num#0}" != "$num" ]; do
        num=''${num#0}
      done
      max_n=$(( 9223372036854775807 / mult ))
      uint_le "$num" "$max_n" || return 1
      if [ "$num" -eq 0 ] && [ "$allow_zero" != "1" ]; then
        return 1
      fi
      PARSED_BYTES=$(( num * mult ))
      return 0
    }

    # Returns 0 iff the current process is in a unified cgroup v2 hierarchy mounted in
    # /proc/self/mountinfo whose inclusive ancestor chain proves BOTH:
    #   - finite effective memory.max      <= $1 (cap_bytes)
    #   - finite effective memory.swap.max <= $2 (swap_bytes)
    verified() {
      local cap_bytes=$1 swap_bytes=$2
      local rel="" hid ctrl cgpath
      if [ ! -r /proc/self/cgroup ]; then return 1; fi
      while IFS=: read -r hid ctrl cgpath; do
        if [ "$hid" = "0" ] && [ -z "$ctrl" ]; then
          rel=$cgpath
          break
        fi
      done < /proc/self/cgroup
      case "$rel" in
        /*) ;;
        *) return 1 ;;
      esac

      local mnt="" sub="" found=0 line cand_root cand_mnt
      if [ ! -r /proc/self/mountinfo ]; then return 1; fi
      while IFS= read -r line; do
        set -f
        # shellcheck disable=SC2086
        set -- $line
        set +f
        [ "$#" -ge 7 ] || continue
        cand_root=$4
        cand_mnt=$5
        shift 5
        while [ "$#" -gt 0 ] && [ "$1" != "-" ]; do
          shift
        done
        if [ "$#" -ge 2 ] && [ "$1" = "-" ] && [ "$2" = "cgroup2" ]; then
          if [ "$cand_root" = "/" ]; then
            sub=$rel
            mnt=$cand_mnt
            found=1
            break
          elif [ "$rel" = "$cand_root" ]; then
            sub=""
            mnt=$cand_mnt
            found=1
            break
          else
            case "$rel" in
              "$cand_root"/*)
                sub=''${rel#"$cand_root"}
                mnt=$cand_mnt
                found=1
                break
                ;;
            esac
          fi
        fi
      done < /proc/self/mountinfo
      [ "$found" -eq 1 ] || return 1

      local mnt_norm=''${mnt%/}
      [ -n "$mnt_norm" ] || mnt_norm="/"
      [ "$sub" = "/" ] && sub=""
      local d
      if [ "$mnt_norm" = "/" ]; then
        d=''${sub:-/}
      else
        d="$mnt_norm$sub"
      fi

      local mem_ok=0 swap_ok=0 v s
      while :; do
        if [ "$mem_ok" -eq 0 ] && [ -r "$d/memory.max" ]; then
          v=""
          IFS= read -r v < "$d/memory.max" || v=""
          if uint_le "$v" "$cap_bytes"; then
            mem_ok=1
          fi
        fi
        if [ "$swap_ok" -eq 0 ] && [ -r "$d/memory.swap.max" ]; then
          s=""
          IFS= read -r s < "$d/memory.swap.max" || s=""
          if uint_le "$s" "$swap_bytes"; then
            swap_ok=1
          fi
        fi
        if [ "$mem_ok" -eq 1 ] && [ "$swap_ok" -eq 1 ]; then
          return 0
        fi
        if [ "$d" = "$mnt_norm" ] || [ "$d" = "/" ] || [ -z "$d" ]; then
          return 1
        fi
        d=''${d%/*}
        [ -n "$d" ] || d="/"
      done
    }
  '';

  # Executed INSIDE the launched standalone scope by `systemd-run`. Unconditionally verifies
  # cgroup v2 containment before exec'ing the payload, so a non-moving launcher or unenforced cap
  # refuses with rc 125 instead of running the payload uncapped.
  inScope = pkgs.writeShellScript "${name}-memory-cap-inscope" ''
    set -uo pipefail
    ${commonLib}
    [ "$#" -gt 0 ] || refuse "no command given"
    parse_bytes ${memArg} 0 || refuse "invalid memoryMax '${memoryMax}'"
    cap_bytes=$PARSED_BYTES
    parse_bytes ${swapArg} 1 || refuse "invalid swapMax '${swapMax}'"
    swap_bytes=$PARSED_BYTES
    verified "$cap_bytes" "$swap_bytes" || refuse "in-scope containment check failed (cgroup v2 memory.max <= ${memoryMax} and memory.swap.max <= ${swapMax} not verified)"
    exec "$@"
  '';
in
if pkgs.stdenv.hostPlatform.isDarwin then
  (pkgs.writeShellScript "${name}-memory-cap" ''
    # Darwin keeps the silent exec omission (nix-config 4f102971).
    exec "$@"
  '').overrideAttrs
    (_: {
      passthru = {
        inScope = null;
      };
    })
else
  (pkgs.writeShellScript "${name}-memory-cap" ''
    set -uo pipefail
    ${commonLib}
    [ "$#" -gt 0 ] || refuse "no command given"
    parse_bytes ${memArg} 0 || refuse "invalid memoryMax '${memoryMax}'"
    cap_bytes=$PARSED_BYTES
    parse_bytes ${swapArg} 1 || refuse "invalid swapMax '${swapMax}'"
    swap_bytes=$PARSED_BYTES

    # Inherited arm: reuse a verified capped ancestor in place, opening zero inner scopes.
    if verified "$cap_bytes" "$swap_bytes"; then
      rc=0
      "$@" || rc=$?
      if [ "$rc" -eq 137 ]; then
        echo "gen-harness: $1 was killed (exit 137), at the ${memoryMax} memory cap or by another SIGKILL: a possible memory regression, and a red" >&2
      fi
      exit "$rc"
    fi

    # Standalone arm: fail closed if systemd-run or the user manager is unavailable or rejects flags.
    if ! command -v systemd-run >/dev/null; then
      refuse "systemd-run is not on PATH"
    fi
    # The probe carries the run's whole flag set so a systemd-run lacking a flag (e.g. systemd < 254
    # without `--expand-environment=no`) fails closed here with a clear cause.
    if ! why=$(systemd-run --user --scope -q --expand-environment=no \
      -p MemoryMax=${memArg} -p MemorySwapMax=${swapArg} true 2>&1); then
      refuse "systemd-run probe failed ($why)"
    fi

    rc=0
    systemd-run --user --scope -q --expand-environment=no \
      -p MemoryMax=${memArg} -p MemorySwapMax=${swapArg} -- ${inScope} "$@" || rc=$?
    if [ "$rc" -eq 137 ]; then
      echo "gen-harness: $1 was killed (exit 137), at the ${memoryMax} memory cap or by another SIGKILL: a possible memory regression, and a red" >&2
    fi
    exit "$rc"
  '').overrideAttrs
    (_: {
      passthru = {
        inherit inScope;
      };
    })

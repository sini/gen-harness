# The commit hook's memory cap (`../memory-cap.nix`, den-hoag-a4rdd, den-hoag-9zhlo) as a sandboxed
# flake CHECK (the CI-gating half; live cgroup v2 placement and whole-hook cells live on the host
# witness plane in `./memory-cap-host.nix`, K3):
#   - K1: a non-moving launcher stub (the pre-9zhlo stub shape) is caught by the in-scope verifier
#     and refused with rc 125, exact refusal line, cause line, and zero payload execution.
#   - K2: the status-plumbing stub explicitly verifies `$1 == ${cap.inScope}` and steps over it so
#     the retained status and argument-preservation cells measure plumbing, not containment, with
#     ZERO env/arg/PATH containment seams in `memory-cap.nix` itself (verified by forged-env + fake
#     `uname` negative control).
#   - K3: the host witness program (`./memory-cap-host.nix`) reports a declared, counted NOT-RUN
#     outcome (0/14 passed, 14/14 NOT-RUN) in the sandbox (no user manager), never a fake pass, and
#     exits 77 under `--require-host`.
#   - K4: Darwin (`hostPlatform.isDarwin = true`) keeps the owner-ruled exec omission
#     (nix-config 4f102971; a4rdd spec §2) without failing closed.
#   - K5/K6/P4: invalid/unparseable `memoryMax` (`7Mi`, `0`, `infinity`) and `swapMax` (`max`) fail
#     closed with rc 125; valid `7168K` + `0` swap pass through to `systemd-run`.
#   - Wiring & published surface: `hooks.{ci,ci-error}.entry` each exec `${hookCap}`, and
#     `lib.memoryCap` equals the internal import.
# The cell count is held with equality.
# shortcut: Linux-only cells (memory-cap.nix execs directly on Darwin); split the expectation when a darwin column builds checks.
{ inputs, ... }:
{
  perSystem =
    { pkgs, config, ... }:
    let
      cells = 39;
      cap = import ../memory-cap.nix {
        inherit pkgs;
        name = "oracle";
        memoryMax = "7M";
        swapMax = "3M";
      };
      capZeroSwap = import ../memory-cap.nix {
        inherit pkgs;
        name = "oracle-zeroswap";
        memoryMax = "7168K";
        swapMax = "0";
      };
      badMemUnit = import ../memory-cap.nix {
        inherit pkgs;
        name = "oracle-bad-unit";
        memoryMax = "7Mi";
        swapMax = "3M";
      };
      badMemZero = import ../memory-cap.nix {
        inherit pkgs;
        name = "oracle-bad-zero";
        memoryMax = "0";
        swapMax = "0";
      };
      badMemInf = import ../memory-cap.nix {
        inherit pkgs;
        name = "oracle-bad-inf";
        memoryMax = "infinity";
        swapMax = "0";
      };
      badSwap = import ../memory-cap.nix {
        inherit pkgs;
        name = "oracle-bad-swap";
        memoryMax = "7M";
        swapMax = "max";
      };
      # K4: exercise the Darwin branch on Linux by setting `hostPlatform.isDarwin = true` while
      # keeping Linux `pkgs.writeShellScript` so the resulting script runs in this sandbox.
      darwinCap = import ../memory-cap.nix {
        pkgs = pkgs // {
          stdenv = pkgs.stdenv // {
            hostPlatform = pkgs.stdenv.hostPlatform // {
              isDarwin = true;
            };
          };
        };
        name = "oracle-darwin";
        memoryMax = "7M";
        swapMax = "3M";
      };
      # The cap exactly as `flakeModule.nix` builds it for this repository's runners.
      hookCap = import ../memory-cap.nix {
        inherit pkgs;
        name = "gen-harness";
      };
      published = inputs.gen-harness.lib.memoryCap {
        inherit pkgs;
        name = "gen-harness";
      };
      memoryCapHost = import ./memory-cap-host.nix {
        inherit pkgs;
        memoryCap = inputs.gen-harness.lib.memoryCap;
        stagedCommitHook = inputs.gen-harness.lib.stagedCommitHook;
      };
      hooks = config.pre-commit.settings.hooks;
    in
    {
      checks.memory-cap = pkgs.runCommand "gen-harness-memory-cap-cells" { } ''
        set -uo pipefail
        bash=${pkgs.bash}/bin/bash
        refusal="gen-harness: memory cap unavailable; refusing to run command"
        cell() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2] want [$3]"; fi; }
        run_cap() { local c=$1; shift; rc=0; "$c" "$@" > out 2> err || rc=$?; }
        run() { run_cap ${cap} "$@"; }
        mkdir stub-lie stub-status stub-postfail stub-fail stub-old stub-forge

        # K1: Non-moving launcher (exact pre-9zhlo stub shape): accepts probe, shifts past `--`,
        # runs the given argv in place WITHOUT moving to a capped cgroup. The in-scope guard must
        # catch this and refuse with rc 125 without running the payload.
        cat > stub-lie/systemd-run <<EOF
        #!$bash
        if [ "\$*" = "--user --scope -q --expand-environment=no -p MemoryMax=7M -p MemorySwapMax=3M true" ]; then exit 0; fi
        case " \$* " in *" -- "*) ;; *) echo "stub-lie: unexpected call \$*" >&2; exit 1;; esac
        while [ "\$1" != -- ]; do shift; done; shift
        exec "\$@"
        EOF

        # K2: Status-plumbing stub: records probe vs launch counts, verifies the exact `inScope`
        # guard path follows `--`, and explicitly steps over `inScope` so status/arg cells test
        # plumbing without any containment seam in `memory-cap.nix`.
        cat > stub-status/systemd-run <<EOF
        #!$bash
        case " \$* " in
          *" -- "*)
            echo launch >> "$PWD/counts"
            printf '%s\n' "\$*" > "$PWD/stub.args"
            while [ "\$1" != -- ]; do shift; done; shift
            if [ "\$1" != "${cap.inScope}" ] && [ "\$1" != "${capZeroSwap.inScope}" ]; then
              echo "stub-status: expected inScope guard after --, got \$1" >&2
              exit 99
            fi
            shift
            exec "\$@"
            ;;
          *" true ")
            echo probe >> "$PWD/counts"
            exit 0
            ;;
          *)
            echo "stub-status: unexpected call \$*" >&2
            exit 1
            ;;
        esac
        EOF

        # Post-probe launch rejection: probe exits 0, scope launch exits 1 without running payload.
        cat > stub-postfail/systemd-run <<EOF
        #!$bash
        case " \$* " in
          *" -- "*) echo "Failed to start transient scope unit" >&2; exit 1 ;;
          *" true ") exit 0 ;;
          *) exit 1 ;;
        esac
        EOF

        # No user manager: every call fails (records probe vs launch counts).
        cat > stub-fail/systemd-run <<EOF
        #!$bash
        case " \$* " in
          *" -- "*) echo launch >> "$PWD/fail.counts" ;;
          *" true ") echo probe >> "$PWD/fail.counts" ;;
        esac
        echo "Failed to connect to bus" >&2
        exit 1
        EOF

        # systemd < 254: bare probe succeeds, `--expand-environment=no` is rejected.
        cat > stub-old/systemd-run <<EOF
        #!$bash
        case " \$* " in *" --expand-environment=no "*) echo "systemd-run: unrecognized option --expand-environment=no" >&2; exit 1;; esac
        [ "\$*" = "--user --scope -q true" ] && exit 0
        echo "stub-old: unexpected call \$*" >&2
        exit 1
        EOF

        # K2 forged-PATH control: fake `uname` claiming Darwin alongside `stub-lie`.
        printf '#!%s\necho Darwin\n' "$bash" > stub-forge/uname
        cp stub-lie/systemd-run stub-forge/systemd-run

        chmod +x stub-lie/systemd-run stub-status/systemd-run stub-postfail/systemd-run \
          stub-fail/systemd-run stub-old/systemd-run stub-forge/uname stub-forge/systemd-run

        {
          # --- K1: non-moving launcher refuses (1..4) ---
          rm -f marker
          PATH=$PWD/stub-lie:$PATH run "$bash" -c 'echo ran > marker; exit 3'
          cell lie-refuses-125 "$rc" 125
          grep -Fxq "$refusal" err && r=exact || r=wrong
          cell lie-refusal-line "$r" exact
          grep -Fq 'gen-harness: cause: in-scope containment check failed' err && c=named || c=unnamed
          cell lie-cause-named "$c" named
          [ ! -e marker ] && m=absent || m=ran
          cell lie-no-payload-marker "$m" absent

          # --- K2: retained status & argument preservation via status-plumbing stub (5..14) ---
          : > counts
          PATH=$PWD/stub-status:$PATH run true;                      cell stub-green "$rc" 0
          PATH=$PWD/stub-status:$PATH run false;                     cell stub-red "$rc" 1
          PATH=$PWD/stub-status:$PATH run "$bash" -c 'exit 75';      cell stub-75-passes-through "$rc" 75
          PATH=$PWD/stub-status:$PATH run "$bash" -c 'kill -9 $$';   cell stub-kill-is-137 "$rc" 137
          grep -q 'killed (exit 137)' err && k=named || k=unnamed
          cell stub-kill-named "$k" named
          cell stub-cap-values "$(cat stub.args)" "--user --scope -q --expand-environment=no -p MemoryMax=7M -p MemorySwapMax=3M -- ${cap.inScope} $bash -c kill -9 \$\$"
          : > counts
          PATH=$PWD/stub-status:$PATH run "$bash" -c 'printf "%s|%s|%s|%s" "$1" "$2" "$3" "$4"' _ 'a b' '${"$"}{HOME}' '$$' '--inscope'
          cell stub-args-preserved "$rc $(cat out)" '0 a b|${"$"}{HOME}|$$|--inscope'
          p_cnt=$(grep -c '^probe$' counts || true)
          l_cnt=$(grep -c '^launch$' counts || true)
          cell stub-probe-and-launch-counts "$p_cnt:$l_cnt" "1:1"

          rm -f marker
          PATH=$PWD/stub-postfail:$PATH run "$bash" -c 'echo ran > marker; exit 0'
          [ "$rc" -ne 0 ] && nz=nonzero || nz=zero
          cell postprobe-nonzero "$nz" nonzero
          [ ! -e marker ] && m=absent || m=ran
          cell postprobe-no-marker "$m" absent

          # --- Fail-closed: unavailable cap (15..26) ---
          rm -f marker
          : > fail.counts
          PATH=$PWD/stub-fail:$PATH run "$bash" -c 'echo ran > marker; echo ran; exit 3'
          cell nobus-refuses-125 "$rc" 125
          grep -Fxq "$refusal" err && r=exact || r=wrong
          cell nobus-refusal-line "$r" exact
          grep -Fq 'Failed to connect to bus' err && c=named || c=unnamed
          cell nobus-cause-named "$c" named
          [ ! -e marker ] && [ ! -s out ] && m=absent || m=ran
          cell nobus-no-payload-marker "$m" absent
          fp_cnt=$(grep -c '^probe$' fail.counts || true)
          fl_cnt=$(grep -c '^launch$' fail.counts || true)
          cell nobus-zero-payload-launches "$fp_cnt:$fl_cnt" "1:0"

          rm -f marker
          PATH=$PWD/stub-old:$PATH run "$bash" -c 'echo ran > marker; exit 3'
          cell oldsystemd-refuses-125 "$rc" 125
          grep -Fxq "$refusal" err && r=exact || r=wrong
          cell oldsystemd-refusal-line "$r" exact
          [ ! -e marker ] && m=absent || m=ran
          cell oldsystemd-no-payload-marker "$m" absent

          rm -f marker
          run "$bash" -c 'echo ran > marker; exit 3'
          cell nopath-refuses-125 "$rc" 125
          grep -Fxq "$refusal" err && r=exact || r=wrong
          cell nopath-refusal-line "$r" exact
          grep -Fq 'systemd-run is not on PATH' err && c=named || c=unnamed
          cell nopath-cause-named "$c" named
          [ ! -e marker ] && m=absent || m=ran
          cell nopath-no-payload-marker "$m" absent

          # --- K5/K6/P4: size parsing fails closed on invalid values; accepts valid K + 0 swap (27..31) ---
          rm -f marker; : > counts
          PATH=$PWD/stub-status:$PATH run_cap ${badMemUnit} "$bash" -c 'echo ran > marker'
          grep -Fxq "$refusal" err && r=exact || r=wrong
          [ ! -e marker ] && [ ! -s counts ] && clean=ok || clean=leaked
          cell bad-memmax-unit "$rc $r $clean" "125 exact ok"

          rm -f marker
          PATH=$PWD/stub-status:$PATH run_cap ${badMemZero} "$bash" -c 'echo ran > marker'
          grep -Fxq "$refusal" err && r=exact || r=wrong
          [ ! -e marker ] && m=absent || m=ran
          cell bad-memmax-zero "$rc $r $m" "125 exact absent"

          rm -f marker
          PATH=$PWD/stub-status:$PATH run_cap ${badMemInf} "$bash" -c 'echo ran > marker'
          grep -Fxq "$refusal" err && r=exact || r=wrong
          [ ! -e marker ] && m=absent || m=ran
          cell bad-memmax-infinity "$rc $r $m" "125 exact absent"

          rm -f marker
          PATH=$PWD/stub-status:$PATH run_cap ${badSwap} "$bash" -c 'echo ran > marker'
          grep -Fxq "$refusal" err && r=exact || r=wrong
          [ ! -e marker ] && m=absent || m=ran
          cell bad-swapmax-invalid "$rc $r $m" "125 exact absent"

          PATH=$PWD/stub-status:$PATH run_cap ${capZeroSwap} true
          cell valid-kib-and-zero-swap "$rc $(cat stub.args)" "0 --user --scope -q --expand-environment=no -p MemoryMax=7168K -p MemorySwapMax=0 -- ${capZeroSwap.inScope} true"

          # --- K2: forged env vars + fake uname=Darwin cannot bypass Linux fail-closed (32) ---
          rm -f marker
          GEN_MEMORY_CAP_INHERITED=1 GEN_MEMORY_CAP_SKIP=1 INSCOPE=0 CAP_BYTES=999999999999 CGROUP_ROOT=/tmp/fake \
            PATH=$PWD/stub-forge:$PATH run "$bash" -c 'echo ran > marker; exit 0'
          grep -Fxq "$refusal" err && r=exact || r=wrong
          [ ! -e marker ] && m=absent || m=ran
          cell forged-env-and-uname-refuses-125 "$rc $r $m" "125 exact absent"

          # --- K4: Darwin keeps owner-ruled exec omission (33..34) ---
          run_cap ${darwinCap} "$bash" -c 'printf "%s|%s" "$1" "$2"; exit 3' _ 'a b' '${"$"}{HOME}'
          [ ! -s err ] && se=empty || se=nonempty
          cell darwin-runs-payload "$rc $(cat out) $se" '3 a b|${"$"}{HOME} empty'
          run_cap ${darwinCap} true
          [ ! -s err ] && se=empty || se=nonempty
          cell darwin-green "$rc $se" "0 empty"

          # --- K3: host witness plane reports declared, counted NOT-RUN in sandbox (35..36) ---
          hrc=0
          ${memoryCapHost}/bin/memory-cap-host-cells > host.out 2> host.err || hrc=$?
          nr=$(grep -c '^NOT-RUN ' host.out || true)
          ps=$(grep -c '^PASS ' host.out || true)
          grep -Fq 'memory-cap-host: 0/14 passed, 0/14 failed, 14/14 NOT-RUN' host.out && hs=exact || hs=wrong
          cell host-witness-sandbox-not-run "$hrc $nr $ps $hs" "0 14 0 exact"

          hrc2=0
          ${memoryCapHost}/bin/memory-cap-host-cells --require-host > host2.out 2> host2.err || hrc2=$?
          grep -Fq 'memory-cap-host: 0/14 passed, 0/14 failed, 14/14 NOT-RUN' host2.out && hs2=exact || hs2=wrong
          cell host-witness-require-host-refuses "$hrc2 $hs2" "77 exact"

          # --- Wiring & published binding (37..39) ---
          for h in ci:${hooks.ci.entry} ci-error:${hooks.ci-error.entry}; do
            grep -qF ${hookCap} "''${h#*:}" && w=capped || w=uncapped
            cell "wiring-''${h%%:*}" "$w" capped
          done
          cell published-is-internal ${published} ${hookCap}
        } > cells.out
        cat cells.out
        n=$(grep -c '^PASS ' cells.out || true)
        f=$(grep -c '^FAIL ' cells.out || true)
        [ "$f" = 0 ] || { echo "memory-cap: $f cell(s) failed"; exit 1; }
        [ "$n" = ${toString cells} ] || { echo "memory-cap: collected $n cells, want exactly ${toString cells}"; exit 1; }
        echo "memory-cap: ${toString cells} cells" > $out
      '';
    };
}

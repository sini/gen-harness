# Host witness plane for `memory-cap.nix`.
#
# Real cgroup v2 placement, ancestor inheritance, swap enforcement, +1-page boundary
# discrimination, standalone scope creation, non-moving launcher refusal on host, inherited-arm
# status and argument preservation, and the whole qualifying staged-commit hook require a live
# Linux systemd user manager with cgroup v2 memory and swap delegation — which the Nix build
# sandbox does not provide and CI runners may lack.
#
# Runs in `apps.<system>.tests-process` and standalone as `apps.<system>.memory-cap-host`:
#   - Host prerequisites present: executes all 15 inert cells (zero Nix payloads, zero evaluators in
#     runtime closure) and requires 15/15 PASS.
#   - Host prerequisites absent: enumerates all 15 cells as `NOT-RUN <cell>: <reason>` and prints
#     `memory-cap-host: 0/15 passed, 0/15 failed, 15/15 NOT-RUN (<reason>)` — never a fake pass.
#     Exits 0 by default (declared, counted not-run in CI), or exits 77 under `--require-host` (for
#     host-witness gates where live containment evidence is mandatory).
{
  pkgs,
  memoryCap,
  stagedCommitHook,
}:
let
  hookCap = memoryCap {
    inherit pkgs;
    name = "gen-harness";
  };
  cap16M = memoryCap {
    inherit pkgs;
    name = "host-16m";
    memoryMax = "16M";
    swapMax = "4M";
  };
  # Same-run red control for the whole qualifying hook: an old-style wrapper that always spawns a
  # standalone systemd scope without checking verified ancestors.
  oldCap = pkgs.writeShellScript "host-old-always-scope-cap" ''
    set -uo pipefail
    systemd-run --user --scope -q --expand-environment=no -p MemoryMax=12G -p MemorySwapMax=2G true >/dev/null 2>&1
    rc=0
    systemd-run --user --scope -q --expand-environment=no -p MemoryMax=12G -p MemorySwapMax=2G -- "$@" || rc=$?
    exit "$rc"
  '';
  planeMarker = pkgs.writeShellScript "host-plane-marker" ''
    set -euo pipefail
    plane=$1
    cg=$(${pkgs.gawk}/bin/awk -F: '$1=="0" && $2=="" {print $3; exit}' /proc/self/cgroup)
    printf 'plane=%s cg=%s\n' "$plane" "$cg" >> "$HOST_MARKER_LOG"
  '';
  dumpArgv = pkgs.writeShellScript "host-dump-argv" ''
    printf 'argc=%d' "$#"
    for a in "$@"; do
      printf '<%s>' "$a"
    done
    printf '\n'
  '';
  inhStatusDriver = pkgs.writeShellScript "host-inh-status-driver" ''
    set -uo pipefail
    rec_dir=$1
    err_file=$2
    outer=$(${pkgs.gawk}/bin/awk -F: '$1=="0" && $2=="" {print $3; exit}' /proc/self/cgroup)
    echo "outer=$outer"
    export PATH="$rec_dir:$PATH"
    r0=0; ${hookCap} true || r0=$?
    r3=0; ${hookCap} ${pkgs.bash}/bin/bash -c 'exit 3' || r3=$?
    r75=0; ${hookCap} ${pkgs.bash}/bin/bash -c 'exit 75' || r75=$?
    r137=0; ${hookCap} ${pkgs.bash}/bin/bash -c 'kill -9 $$' 2>"$err_file" || r137=$?
    args=$(${hookCap} ${dumpArgv} 'a b' 'c"d' "e'f" "" '${"$"}{HOME}' '$$')
    inh_cg=$(${hookCap} ${pkgs.gawk}/bin/awk -F: '$1=="0" && $2=="" {print $3; exit}' /proc/self/cgroup)
    echo "st $r0 $r3 $r75 $r137"
    echo "args=$args"
    echo "inh_cg=$inh_cg"
  '';
  mkHookFor =
    label: capDrv:
    let
      ciRunner = pkgs.writeShellScript "host-${label}-ci" ''
        exec ${capDrv} ${planeMarker} ci
      '';
      ciErrorRunner = pkgs.writeShellScript "host-${label}-ci-error" ''
        exec ${capDrv} ${planeMarker} ci-error
      '';
      cfg = pkgs.writeText "host-${label}-pre-commit.yaml" ''
        repos:
          - repo: local
            hooks:
              - {id: ci, name: ci, entry: ${ciRunner}, language: unsupported, files: '\.nix$', pass_filenames: false}
              - {id: ci-error, name: ci-error, entry: ${ciErrorRunner}, language: unsupported, files: '\.nix$', pass_filenames: false}
      '';
    in
    stagedCommitHook {
      inherit pkgs;
      package = pkgs.pre-commit;
      configFile = cfg;
      rev = null;
      wholeTree = [ "\\.nix$" ];
    };
  newHook = mkHookFor "new" hookCap;
  oldHook = mkHookFor "old" oldCap;
in
pkgs.writeShellScriptBin "memory-cap-host-cells" ''
  set -uo pipefail
  bash=${pkgs.bash}/bin/bash
  awk=${pkgs.gawk}/bin/awk
  grep=${pkgs.gnugrep}/bin/grep
  git=${pkgs.git}/bin/git
  mktemp=${pkgs.coreutils}/bin/mktemp
  mkdir=${pkgs.coreutils}/bin/mkdir
  rm=${pkgs.coreutils}/bin/rm
  cat=${pkgs.coreutils}/bin/cat
  chmod=${pkgs.coreutils}/bin/chmod
  wc=${pkgs.coreutils}/bin/wc
  sleep=${pkgs.coreutils}/bin/sleep
  uname=${pkgs.coreutils}/bin/uname

  require_host=0
  case "''${1:-}" in
    "") ;;
    --require-host) require_host=1 ;;
    *)
      echo "memory-cap-host: CONTROL FAILED: unknown argument '$1'" >&2
      exit 2
      ;;
  esac

  CELLS=(
    inherited-law-scope
    inherited-sibling-control
    inherited-exact-12g-boundary
    inherited-12g-plus-1page-rejected
    inherited-16m-exact-and-plus-1page
    inherited-swap-unbounded-rejected
    inherited-swap-plus-1page-rejected
    inherited-unlimited-leaf-under-capped-slice
    standalone-placement-from-uncapped
    standalone-forged-env-does-not-inherit
    host-unavailable-and-nonmoving-refuse
    host-status-and-args-real-manager
    inherited-status-and-args-real-manager
    whole-hook-qualifying-inherited
    whole-hook-old-red-and-md-controls
  )
  TOTAL=''${#CELLS[@]}

  not_run() {
    local reason=$1 c
    for c in "''${CELLS[@]}"; do
      printf 'NOT-RUN %s: %s\n' "$c" "$reason"
    done
    printf 'memory-cap-host: 0/%s passed, 0/%s failed, %s/%s NOT-RUN (%s)\n' \
      "$TOTAL" "$TOTAL" "$TOTAL" "$TOTAL" "$reason"
    if [ "$require_host" -eq 1 ]; then
      exit 77
    fi
    exit 0
  }

  # Prerequisite check: Linux + systemd-run + systemctl + live user manager with cgroup v2 memory & swap delegation.
  if [ "$("$uname" -s)" != Linux ]; then
    not_run "non-Linux host ($("$uname" -s))"
  fi
  real_sr=$(command -v systemd-run 2>&1) || not_run "systemd-run not on PATH"
  real_sc=$(command -v systemctl 2>&1) || not_run "systemctl not on PATH"
  [ -r /proc/self/cgroup ] && [ -r /proc/self/mountinfo ] || not_run "/proc/self/cgroup or mountinfo unreadable"

  probe_err=""
  probe_rc=0
  probe_err=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=12G -p MemorySwapMax=0 \
    "$bash" -c '
      c=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      [ -n "$c" ] || { echo "no unified cgroup v2 entry"; exit 1; }
      [ -r "/sys/fs/cgroup$c/memory.max" ] || { echo "memory.max unreadable under /sys/fs/cgroup$c"; exit 1; }
      [ -r "/sys/fs/cgroup$c/memory.swap.max" ] || { echo "memory.swap.max unreadable under /sys/fs/cgroup$c"; exit 1; }
      m=$('"$cat"' "/sys/fs/cgroup$c/memory.max")
      s=$('"$cat"' "/sys/fs/cgroup$c/memory.swap.max")
      [ "$m" = "12884901888" ] || { echo "memory.max=$m want 12884901888"; exit 1; }
      [ "$s" = "0" ] || { echo "memory.swap.max=$s want 0"; exit 1; }
    ' 2>&1) || probe_rc=$?
  if [ "$probe_rc" -ne 0 ]; then
    probe_one=''${probe_err//$'\n'/ | }
    not_run "systemd user manager / cgroup v2 memory+swap delegation unavailable: $probe_one"
  fi

  t=$("$mktemp" -d "''${TMPDIR:-/tmp}/memory-cap-host.XXXXXX")
  slice_hold_unit="genmemcaphold$$.service"
  slice_name="genmemcap$$.slice"
  cleanup() {
    "$real_sc" --user stop "$slice_hold_unit" "$slice_name" >/dev/null 2>&1 || true
    "$rm" -rf "$t"
  }
  trap cleanup EXIT

  # Helper: build a pass-through systemd-run recorder directory at $1 logging to $2.
  make_recorder() {
    local dir=$1 log=$2
    "$mkdir" -p "$dir"
    : > "$log"
    cat > "$dir/systemd-run" <<REC
  #!$bash
  case " \$* " in
    *" -- "*) echo "LAUNCH \$*" >> "$log" ;;
    *" true ") echo "PROBE \$*" >> "$log" ;;
    *) echo "OTHER \$*" >> "$log" ;;
  esac
  exec "$real_sr" "\$@"
  REC
    "$chmod" +x "$dir/systemd-run"
  }

  # Inert payload: prints cgroup, memory.max, memory.swap.max; writes marker file if $1 set; exits $2.
  cat > "$t/payload.sh" <<PAY
  #!$bash
  set -euo pipefail
  c=\$($awk -F: '\$1=="0" && \$2=="" {print \$3; exit}' /proc/self/cgroup)
  m=\$($cat "/sys/fs/cgroup\$c/memory.max")
  s=\$($cat "/sys/fs/cgroup\$c/memory.swap.max")
  printf 'cg=%s max=%s swap=%s\n' "\$c" "\$m" "\$s"
  if [ -n "\''${1:-}" ]; then echo ran > "\$1"; fi
  exit "\''${2:-0}"
  PAY
  "$chmod" +x "$t/payload.sh"

  passed=0
  failed=0
  record() {
    local name=$1 ok=$2 detail=$3
    if [ "$ok" = "1" ]; then
      printf 'PASS %s (%s)\n' "$name" "$detail"
      passed=$((passed + 1))
    else
      printf 'FAIL %s: %s\n' "$name" "$detail"
      failed=$((failed + 1))
    fi
  }

  # Exact placement predicate: payload cgroup equals outer cgroup or is a strict descendant of it.
  in_subtree() {
    local child=$1 parent=$2
    [ "$child" = "$parent" ] && return 0
    case "$child" in
      "$parent"/*) return 0 ;;
      *) return 1 ;;
    esac
  }

  # 1 & 2: Inherited placement under law-form outer scope (12G, swap 0) + sibling control.
  make_recorder "$t/rec1" "$t/rec1.log"
  out1=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=12G -p MemorySwapMax=0 \
    "$bash" -c '
      outer=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      echo "outer=$outer"
      rc=0
      inh=$(PATH="'"$t"'/rec1:$PATH" '"${hookCap}"' "'"$t"'/payload.sh" "'"$t"'/m1" 0 2>&1) || rc=$?
      echo "inh_rc=$rc $inh"
      sib=$("'"$real_sr"'" --user --scope -q --expand-environment=no "'"$t"'/payload.sh" "" 0 2>&1)
      echo "sib $sib"
      true
    ' 2>&1)
  outer1=$(printf '%s\n' "$out1" | "$awk" -F= '/^outer=/{print $2; exit}')
  inh1_cg=$(printf '%s\n' "$out1" | "$awk" '/^inh_rc=/{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  inh1_rc=$(printf '%s\n' "$out1" | "$awk" '/^inh_rc=/{sub(/^inh_rc=/,"",$1); print $1; exit}')
  sib1_cg=$(printf '%s\n' "$out1" | "$awk" '/^sib /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  l1=$("$grep" -c '^LAUNCH ' "$t/rec1.log" || true)
  p1=$("$grep" -c '^PROBE ' "$t/rec1.log" || true)
  if [ "$inh1_rc" = "0" ] && [ -f "$t/m1" ] && in_subtree "$inh1_cg" "$outer1" && [ "$l1" = "0" ] && [ "$p1" = "0" ]; then
    record inherited-law-scope 1 "cg=$inh1_cg launches=$l1 probes=$p1"
  else
    record inherited-law-scope 0 "rc=$inh1_rc outer=$outer1 inh=$inh1_cg launches=$l1 probes=$p1 out=$out1"
  fi
  if [ -n "$sib1_cg" ] && ! in_subtree "$sib1_cg" "$outer1"; then
    record inherited-sibling-control 1 "sibling=$sib1_cg outside outer=$outer1"
  else
    record inherited-sibling-control 0 "expected sibling outside $outer1, got $sib1_cg"
  fi

  # 3 & 4: Exact 12G boundary (12884901888) inherits; 12G + 1 page (12884905984) does NOT inherit.
  make_recorder "$t/rec3" "$t/rec3.log"
  out3=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=12884901888 -p MemorySwapMax=0 \
    "$bash" -c '
      outer=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      echo "outer=$outer"
      res=$(PATH="'"$t"'/rec3:$PATH" '"${hookCap}"' "'"$t"'/payload.sh" "" 0 2>&1)
      echo "res $res"
      true
    ' 2>&1)
  outer3=$(printf '%s\n' "$out3" | "$awk" -F= '/^outer=/{print $2; exit}')
  cg3=$(printf '%s\n' "$out3" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  l3=$("$grep" -c '^LAUNCH ' "$t/rec3.log" || true)
  if [ -n "$outer3" ] && in_subtree "$cg3" "$outer3" && [ "$l3" = "0" ]; then
    record inherited-exact-12g-boundary 1 "12884901888 inherited launches=$l3"
  else
    record inherited-exact-12g-boundary 0 "outer=$outer3 cg=$cg3 launches=$l3"
  fi

  make_recorder "$t/rec4" "$t/rec4.log"
  out4=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=12884905984 -p MemorySwapMax=0 \
    "$bash" -c '
      outer=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      echo "outer=$outer"
      res=$(PATH="'"$t"'/rec4:$PATH" '"${hookCap}"' "'"$t"'/payload.sh" "" 0 2>&1)
      echo "res $res"
      true
    ' 2>&1)
  outer4=$(printf '%s\n' "$out4" | "$awk" -F= '/^outer=/{print $2; exit}')
  cg4=$(printf '%s\n' "$out4" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  max4=$(printf '%s\n' "$out4" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^max=/){sub(/^max=/,"",$i); print $i; exit}}')
  sw4=$(printf '%s\n' "$out4" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^swap=/){sub(/^swap=/,"",$i); print $i; exit}}')
  l4=$("$grep" -c '^LAUNCH ' "$t/rec4.log" || true)
  p4=$("$grep" -c '^PROBE ' "$t/rec4.log" || true)
  if [ -n "$cg4" ] && ! in_subtree "$cg4" "$outer4" && [ "$max4" = "12884901888" ] && [ "$sw4" = "2147483648" ] && [ "$l4" = "1" ] && [ "$p4" = "1" ]; then
    record inherited-12g-plus-1page-rejected 1 "12G+4096 went standalone max=$max4 swap=$sw4 launches=$l4 probes=$p4"
  else
    record inherited-12g-plus-1page-rejected 0 "outer=$outer4 cg=$cg4 max=$max4 swap=$sw4 launches=$l4 probes=$p4"
  fi

  # 5: 16M / 4M exact vs 16M + 1 page (16777216 vs 16781312) (M-suffix parsing).
  make_recorder "$t/rec5a" "$t/rec5a.log"
  out5a=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=16777216 -p MemorySwapMax=4194304 \
    "$bash" -c '
      outer=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      echo "outer=$outer"
      res=$(PATH="'"$t"'/rec5a:$PATH" '"${cap16M}"' "'"$t"'/payload.sh" "" 0 2>&1)
      echo "res $res"
      true
    ' 2>&1)
  outer5a=$(printf '%s\n' "$out5a" | "$awk" -F= '/^outer=/{print $2; exit}')
  cg5a=$(printf '%s\n' "$out5a" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  l5a=$("$grep" -c '^LAUNCH ' "$t/rec5a.log" || true)

  make_recorder "$t/rec5b" "$t/rec5b.log"
  out5b=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=16781312 -p MemorySwapMax=4194304 \
    "$bash" -c '
      outer=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      echo "outer=$outer"
      res=$(PATH="'"$t"'/rec5b:$PATH" '"${cap16M}"' "'"$t"'/payload.sh" "" 0 2>&1)
      echo "res $res"
      true
    ' 2>&1)
  outer5b=$(printf '%s\n' "$out5b" | "$awk" -F= '/^outer=/{print $2; exit}')
  cg5b=$(printf '%s\n' "$out5b" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  max5b=$(printf '%s\n' "$out5b" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^max=/){sub(/^max=/,"",$i); print $i; exit}}')
  l5b=$("$grep" -c '^LAUNCH ' "$t/rec5b.log" || true)
  if in_subtree "$cg5a" "$outer5a" && [ "$l5a" = "0" ] && ! in_subtree "$cg5b" "$outer5b" && [ "$max5b" = "16777216" ] && [ "$l5b" = "1" ]; then
    record inherited-16m-exact-and-plus-1page 1 "exact16M launches=$l5a; 16M+4096 standalone max=$max5b launches=$l5b"
  else
    record inherited-16m-exact-and-plus-1page 0 "5a: outer=$outer5a cg=$cg5a l=$l5a | 5b: outer=$outer5b cg=$cg5b max=$max5b l=$l5b"
  fi

  # 6: Swap predicate — outer MemoryMax=12G WITHOUT MemorySwapMax (swap=max) MUST NOT inherit.
  make_recorder "$t/rec6" "$t/rec6.log"
  out6=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=12G \
    "$bash" -c '
      outer=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      oswap=$('"$cat"' "/sys/fs/cgroup$outer/memory.swap.max")
      echo "outer=$outer oswap=$oswap"
      res=$(PATH="'"$t"'/rec6:$PATH" '"${hookCap}"' "'"$t"'/payload.sh" "" 0 2>&1)
      echo "res $res"
      true
    ' 2>&1)
  outer6=$(printf '%s\n' "$out6" | "$awk" '/^outer=/{sub(/^outer=/,"",$1); print $1; exit}')
  oswap6=$(printf '%s\n' "$out6" | "$awk" '/^outer=/{sub(/^oswap=/,"",$2); print $2; exit}')
  cg6=$(printf '%s\n' "$out6" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  sw6=$(printf '%s\n' "$out6" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^swap=/){sub(/^swap=/,"",$i); print $i; exit}}')
  l6=$("$grep" -c '^LAUNCH ' "$t/rec6.log" || true)
  if [ "$oswap6" = "max" ] && [ -n "$cg6" ] && ! in_subtree "$cg6" "$outer6" && [ "$sw6" = "2147483648" ] && [ "$l6" = "1" ]; then
    record inherited-swap-unbounded-rejected 1 "outer swap=$oswap6 rejected -> standalone swap=$sw6 launches=$l6"
  else
    record inherited-swap-unbounded-rejected 0 "outer=$outer6 oswap=$oswap6 cg=$cg6 sw=$sw6 launches=$l6"
  fi

  # 7: Swap +1-page boundary — outer MemoryMax=16M MemorySwapMax=4M+4096 (4198400) MUST NOT inherit.
  make_recorder "$t/rec7" "$t/rec7.log"
  out7=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=16777216 -p MemorySwapMax=4198400 \
    "$bash" -c '
      outer=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      echo "outer=$outer"
      res=$(PATH="'"$t"'/rec7:$PATH" '"${cap16M}"' "'"$t"'/payload.sh" "" 0 2>&1)
      echo "res $res"
      true
    ' 2>&1)
  outer7=$(printf '%s\n' "$out7" | "$awk" -F= '/^outer=/{print $2; exit}')
  cg7=$(printf '%s\n' "$out7" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  sw7=$(printf '%s\n' "$out7" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^swap=/){sub(/^swap=/,"",$i); print $i; exit}}')
  l7=$("$grep" -c '^LAUNCH ' "$t/rec7.log" || true)
  if [ -n "$cg7" ] && ! in_subtree "$cg7" "$outer7" && [ "$sw7" = "4194304" ] && [ "$l7" = "1" ]; then
    record inherited-swap-plus-1page-rejected 1 "swap 4M+4096 rejected -> standalone swap=$sw7 launches=$l7"
  else
    record inherited-swap-plus-1page-rejected 0 "outer=$outer7 cg=$cg7 sw=$sw7 launches=$l7"
  fi

  # 8: Unlimited leaf scope below a finite parent slice (with swap 0 -> inherits; with swap infinity -> standalone).
  "$real_sr" --user -q --unit="$slice_hold_unit" --slice="$slice_name" "$sleep" 60
  "$real_sc" --user set-property --runtime "$slice_name" MemoryMax=12G MemorySwapMax=0
  make_recorder "$t/rec8a" "$t/rec8a.log"
  out8a=$("$real_sr" --user --scope -q --expand-environment=no --slice="$slice_name" \
    "$bash" -c '
      leaf=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      lmax=$('"$cat"' "/sys/fs/cgroup$leaf/memory.max")
      pmax=$('"$cat"' "/sys/fs/cgroup''${leaf%/*}/memory.max")
      pswap=$('"$cat"' "/sys/fs/cgroup''${leaf%/*}/memory.swap.max")
      echo "leaf=$leaf lmax=$lmax pmax=$pmax pswap=$pswap"
      res=$(PATH="'"$t"'/rec8a:$PATH" '"${hookCap}"' "'"$t"'/payload.sh" "" 0 2>&1)
      echo "res $res"
      true
    ' 2>&1)
  leaf8a=$(printf '%s\n' "$out8a" | "$awk" '/^leaf=/{sub(/^leaf=/,"",$1); print $1; exit}')
  lmax8a=$(printf '%s\n' "$out8a" | "$awk" '/^leaf=/{sub(/^lmax=/,"",$2); print $2; exit}')
  pmax8a=$(printf '%s\n' "$out8a" | "$awk" '/^leaf=/{sub(/^pmax=/,"",$3); print $3; exit}')
  pswap8a=$(printf '%s\n' "$out8a" | "$awk" '/^leaf=/{sub(/^pswap=/,"",$4); print $4; exit}')
  cg8a=$(printf '%s\n' "$out8a" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  l8a=$("$grep" -c '^LAUNCH ' "$t/rec8a.log" || true)

  "$real_sc" --user set-property --runtime "$slice_name" MemorySwapMax=infinity
  make_recorder "$t/rec8b" "$t/rec8b.log"
  out8b=$("$real_sr" --user --scope -q --expand-environment=no --slice="$slice_name" \
    "$bash" -c '
      leaf=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      echo "leaf=$leaf"
      res=$(PATH="'"$t"'/rec8b:$PATH" '"${hookCap}"' "'"$t"'/payload.sh" "" 0 2>&1)
      echo "res $res"
      true
    ' 2>&1)
  leaf8b=$(printf '%s\n' "$out8b" | "$awk" -F= '/^leaf=/{print $2; exit}')
  cg8b=$(printf '%s\n' "$out8b" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  l8b=$("$grep" -c '^LAUNCH ' "$t/rec8b.log" || true)
  "$real_sc" --user stop "$slice_hold_unit" "$slice_name" >/dev/null 2>&1 || true

  if [ "$lmax8a" = "max" ] && [ "$pmax8a" = "12884901888" ] && [ "$pswap8a" = "0" ] \
     && in_subtree "$cg8a" "$leaf8a" && [ "$l8a" = "0" ] \
     && ! in_subtree "$cg8b" "$leaf8b" && [ "$l8b" = "1" ]; then
    record inherited-unlimited-leaf-under-capped-slice 1 "capped-slice inherited launches=$l8a; swap-inf slice standalone launches=$l8b"
  else
    record inherited-unlimited-leaf-under-capped-slice 0 "8a: lmax=$lmax8a pmax=$pmax8a pswap=$pswap8a cg=$cg8a leaf=$leaf8a l=$l8a | 8b: cg=$cg8b leaf=$leaf8b l=$l8b"
  fi

  # 9: Standalone placement from uncapped sibling scope + direct-launch control.
  make_recorder "$t/rec9" "$t/rec9.log"
  out9=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=infinity -p MemorySwapMax=infinity \
    "$bash" -c '
      caller=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      cmax=$('"$cat"' "/sys/fs/cgroup$caller/memory.max")
      echo "caller=$caller cmax=$cmax"
      res=$(PATH="'"$t"'/rec9:$PATH" '"${hookCap}"' "'"$t"'/payload.sh" "'"$t"'/m9" 0 2>&1)
      echo "res $res"
      dir=$("'"$t"'/payload.sh" "" 0 2>&1)
      echo "dir $dir"
      true
    ' 2>&1)
  caller9=$(printf '%s\n' "$out9" | "$awk" '/^caller=/{sub(/^caller=/,"",$1); print $1; exit}')
  cmax9=$(printf '%s\n' "$out9" | "$awk" '/^caller=/{sub(/^cmax=/,"",$2); print $2; exit}')
  cg9=$(printf '%s\n' "$out9" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  max9=$(printf '%s\n' "$out9" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^max=/){sub(/^max=/,"",$i); print $i; exit}}')
  sw9=$(printf '%s\n' "$out9" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^swap=/){sub(/^swap=/,"",$i); print $i; exit}}')
  dir9_cg=$(printf '%s\n' "$out9" | "$awk" '/^dir /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  dir9_max=$(printf '%s\n' "$out9" | "$awk" '/^dir /{for(i=1;i<=NF;i++) if($i~/^max=/){sub(/^max=/,"",$i); print $i; exit}}')
  l9=$("$grep" -c '^LAUNCH ' "$t/rec9.log" || true)
  p9=$("$grep" -c '^PROBE ' "$t/rec9.log" || true)
  if [ "$cmax9" = "max" ] && [ -f "$t/m9" ] && [ "$cg9" != "$caller9" ] && [ "$max9" = "12884901888" ] && [ "$sw9" = "2147483648" ] \
     && [ "$l9" = "1" ] && [ "$p9" = "1" ] && [ "$dir9_cg" = "$caller9" ] && [ "$dir9_max" = "max" ]; then
    record standalone-placement-from-uncapped 1 "new scope max=$max9 swap=$sw9 launches=$l9 probes=$p9; direct control uncapped"
  else
    record standalone-placement-from-uncapped 0 "caller=$caller9 cmax=$cmax9 cg=$cg9 max=$max9 sw=$sw9 l=$l9 p=$p9 dir_cg=$dir9_cg dir_max=$dir9_max"
  fi

  # 10: Forged inheritance env markers in uncapped caller MUST NOT select inherited path.
  make_recorder "$t/rec10" "$t/rec10.log"
  out10=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=infinity -p MemorySwapMax=infinity \
    "$bash" -c '
      caller=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      echo "caller=$caller"
      res=$(GEN_MEMORY_CAP_INHERITED=1 GEN_MEMORY_CAP_SKIP=1 INSCOPE=0 CAP_BYTES=999999999999 \
        PATH="'"$t"'/rec10:$PATH" '"${hookCap}"' "'"$t"'/payload.sh" "" 0 2>&1)
      echo "res $res"
      true
    ' 2>&1)
  caller10=$(printf '%s\n' "$out10" | "$awk" -F= '/^caller=/{print $2; exit}')
  cg10=$(printf '%s\n' "$out10" | "$awk" '/^res /{for(i=1;i<=NF;i++) if($i~/^cg=/){sub(/^cg=/,"",$i); print $i; exit}}')
  l10=$("$grep" -c '^LAUNCH ' "$t/rec10.log" || true)
  if [ -n "$cg10" ] && [ "$cg10" != "$caller10" ] && [ "$l10" = "1" ]; then
    record standalone-forged-env-does-not-inherit 1 "forged env went standalone launches=$l10"
  else
    record standalone-forged-env-does-not-inherit 0 "caller=$caller10 cg=$cg10 launches=$l10"
  fi

  # 11: Host unavailable cap (stub-fail) + non-moving launcher (stub-lie) from uncapped caller.
  "$mkdir" -p "$t/stub-fail" "$t/stub-lie"
  printf '#!%s\necho "forced no bus" >&2; exit 1\n' "$bash" > "$t/stub-fail/systemd-run"
  printf '#!%s\ncase " $* " in *" -- "*) while [ "$1" != -- ]; do shift; done; shift; exec "$@";; esac\nexit 0\n' "$bash" > "$t/stub-lie/systemd-run"
  "$chmod" +x "$t/stub-fail/systemd-run" "$t/stub-lie/systemd-run"
  out11=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=infinity -p MemorySwapMax=infinity \
    "$bash" -c '
      rc_f=0; PATH="'"$t"'/stub-fail:$PATH" '"${hookCap}"' "'"$t"'/payload.sh" "'"$t"'/m11f" 3 >"'"$t"'/o11f" 2>"'"$t"'/e11f" || rc_f=$?
      rc_l=0; PATH="'"$t"'/stub-lie:$PATH"  '"${hookCap}"' "'"$t"'/payload.sh" "'"$t"'/m11l" 3 >"'"$t"'/o11l" 2>"'"$t"'/e11l" || rc_l=$?
      echo "rc_f=$rc_f rc_l=$rc_l"
      true
    ' 2>&1)
  rc11f=$(printf '%s\n' "$out11" | "$awk" '/^rc_f=/{sub(/^rc_f=/,"",$1); print $1; exit}')
  rc11l=$(printf '%s\n' "$out11" | "$awk" '/^rc_f=/{sub(/^rc_l=/,"",$2); print $2; exit}')
  refusal="gen-harness: memory cap unavailable; refusing to run command"
  if [ "$rc11f" = "125" ] && [ "$rc11l" = "125" ] \
     && [ ! -e "$t/m11f" ] && [ ! -e "$t/m11l" ] \
     && "$grep" -Fxq "$refusal" "$t/e11f" && "$grep" -Fxq "$refusal" "$t/e11l"; then
    record host-unavailable-and-nonmoving-refuse 1 "stub-fail rc=$rc11f stub-lie rc=$rc11l both refused, 0 markers"
  else
    record host-unavailable-and-nonmoving-refuse 0 "rc_f=$rc11f rc_l=$rc11l e_f=$($cat "$t/e11f") e_l=$($cat "$t/e11l")"
  fi

  # 12: Real-manager status & argument preservation (standalone only — caller scope is infinity: 0, 3, 75, 137 named, HOME/PID literals).
  out12=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=infinity -p MemorySwapMax=infinity \
    "$bash" -c '
      r0=0; '"${hookCap}"' true || r0=$?
      r3=0; '"${hookCap}"' "'"$bash"'" -c "exit 3" || r3=$?
      r75=0; '"${hookCap}"' "'"$bash"'" -c "exit 75" || r75=$?
      r137=0; '"${hookCap}"' "'"$bash"'" -c "kill -9 \$\$" 2>"'"$t"'/e12" || r137=$?
      args=$('"${hookCap}"' "'"$bash"'" -c "printf \"%s|%s|%s\" \"\$1\" \"\$2\" \"\$3\"" _ "a b" "\${"$"}{HOME}" "\$\$")
      echo "st $r0 $r3 $r75 $r137"
      echo "args=$args"
      true
    ' 2>&1)
  st12=$(printf '%s\n' "$out12" | "$awk" '/^st /{print $2,$3,$4,$5; exit}')
  args12=$(printf '%s\n' "$out12" | "$awk" '/^args=/{sub(/^args=/,""); print; exit}')
  if [ "$st12" = "0 3 75 137" ] && [ "$args12" = 'a b|${"$"}{HOME}|$$' ] && "$grep" -q 'killed (exit 137)' "$t/e12"; then
    record host-status-and-args-real-manager 1 "statuses=[$st12] 137-named args=[$args12]"
  else
    record host-status-and-args-real-manager 0 "st=[$st12] args=[$args12] err=$($cat "$t/e12")"
  fi

  # 13: Real-manager status, signal, and argument preservation on the inherited arm (outer 12G/0-swap scope, 0 launches/probes).
  make_recorder "$t/rec12b" "$t/rec12b.log"
  out12b=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=12G -p MemorySwapMax=0 \
    ${inhStatusDriver} "$t/rec12b" "$t/e12b" 2>&1)
  outer12b=$(printf '%s\n' "$out12b" | "$awk" -F= '/^outer=/{print $2; exit}')
  inh_cg12b=$(printf '%s\n' "$out12b" | "$awk" -F= '/^inh_cg=/{print $2; exit}')
  st12b=$(printf '%s\n' "$out12b" | "$awk" '/^st /{print $2,$3,$4,$5; exit}')
  args12b=$(printf '%s\n' "$out12b" | "$awk" '/^args=/{sub(/^args=/,""); print; exit}')
  l12b=$("$grep" -c '^LAUNCH ' "$t/rec12b.log" || true)
  p12b=$("$grep" -c '^PROBE ' "$t/rec12b.log" || true)
  want_args12b="argc=6<a b><c\"d><e'f><><\${"$"}{HOME}><\$\$>"
  if [ "$st12b" = "0 3 75 137" ] && [ "$args12b" = "$want_args12b" ] \
     && "$grep" -q 'killed (exit 137)' "$t/e12b" \
     && [ -n "$outer12b" ] && in_subtree "$inh_cg12b" "$outer12b" \
     && [ "$l12b" = "0" ] && [ "$p12b" = "0" ]; then
    record inherited-status-and-args-real-manager 1 "statuses=[$st12b] 137-named args=[$args12b] launches=$l12b probes=$p12b"
  else
    record inherited-status-and-args-real-manager 0 "st=[$st12b] args=[$args12b] want=[$want_args12b] launches=$l12b probes=$p12b outer=$outer12b inh_cg=$inh_cg12b err=$($cat "$t/e12b") out=$out12b"
  fi

  # 14 & 15: Whole qualifying hook under one real outer 12G/0-swap cap (new hook vs old-cap red control vs md-only control).
  repo="$t/hook-repo"
  "$mkdir" -p "$repo" "$t/pre-commit-home"
  export PRE_COMMIT_HOME="$t/pre-commit-home"
  "$git" -C "$repo" init -q
  "$git" -C "$repo" config user.name test
  "$git" -C "$repo" config user.email test@example.com
  echo init > "$repo/init.txt"
  "$git" -C "$repo" add init.txt
  "$git" -C "$repo" commit -q -m init

  make_recorder "$t/rec13" "$t/rec13.log"
  make_recorder "$t/rec14old" "$t/rec14old.log"
  make_recorder "$t/rec14md" "$t/rec14md.log"
  : > "$t/mark13.log"
  : > "$t/mark14old.log"
  : > "$t/mark14md.log"

  out13=$("$real_sr" --user --scope -q --expand-environment=no -p MemoryMax=12G -p MemorySwapMax=0 \
    "$bash" -c '
      set -uo pipefail
      outer=$('"$awk"' -F: "\$1==\"0\" && \$2==\"\" {print \$3; exit}" /proc/self/cgroup)
      echo "outer=$outer"
      cd "'"$repo"'"
      echo "{}" > a.nix
      "'"$git"'" add a.nix
      rc_new=0
      HOST_MARKER_LOG="'"$t"'/mark13.log" PATH="'"$t"'/rec13:$PATH" '"${newHook.hook}"' >"'"$t"'/h13.out" 2>&1 || rc_new=$?
      rc_old=0
      HOST_MARKER_LOG="'"$t"'/mark14old.log" PATH="'"$t"'/rec14old:$PATH" '"${oldHook.hook}"' >"'"$t"'/h14old.out" 2>&1 || rc_old=$?
      "'"$git"'" reset -q HEAD a.nix
      "'"$rm"'" -f a.nix
      echo hi > doc.md
      "'"$git"'" add doc.md
      rc_md=0
      HOST_MARKER_LOG="'"$t"'/mark14md.log" PATH="'"$t"'/rec14md:$PATH" '"${newHook.hook}"' >"'"$t"'/h14md.out" 2>&1 || rc_md=$?
      echo "rcs $rc_new $rc_old $rc_md"
      true
    ' 2>&1)
  outer13=$(printf '%s\n' "$out13" | "$awk" -F= '/^outer=/{print $2; exit}')
  rcs13=$(printf '%s\n' "$out13" | "$awk" '/^rcs /{print $2,$3,$4; exit}')
  rc_new=''${rcs13%% *}; rest=''${rcs13#* }; rc_old=''${rest%% *}; rc_md=''${rest#* }

  l13=$("$grep" -c '^LAUNCH ' "$t/rec13.log" || true)
  p13=$("$grep" -c '^PROBE ' "$t/rec13.log" || true)
  ci13=$("$grep" -Fx "plane=ci cg=$outer13" "$t/mark13.log" | "$wc" -l)
  ce13=$("$grep" -Fx "plane=ci-error cg=$outer13" "$t/mark13.log" | "$wc" -l)
  if [ "$rc_new" = "0" ] && [ "$ci13" = "1" ] && [ "$ce13" = "1" ] && [ "$l13" = "0" ] && [ "$p13" = "0" ]; then
    record whole-hook-qualifying-inherited 1 "both planes in outer=$outer13, inner_launches=$l13 probes=$p13 (1 total payload scope)"
  else
    record whole-hook-qualifying-inherited 0 "rc=$rc_new ci=$ci13 ce=$ce13 launches=$l13 probes=$p13 marks=$($cat "$t/mark13.log") hook=$($cat "$t/h13.out")"
  fi

  l14old=$("$grep" -c '^LAUNCH ' "$t/rec14old.log" || true)
  old_ci_cg=$("$awk" '/^plane=ci /{sub(/^cg=/,"",$2); print $2; exit}' "$t/mark14old.log")
  old_ce_cg=$("$awk" '/^plane=ci-error /{sub(/^cg=/,"",$2); print $2; exit}' "$t/mark14old.log")
  md_lines=$("$wc" -l < "$t/mark14md.log")
  l14md=$("$grep" -c '^LAUNCH ' "$t/rec14md.log" || true)
  if [ "$rc_old" = "0" ] && [ "$l14old" = "2" ] && [ -n "$old_ci_cg" ] && [ -n "$old_ce_cg" ] \
     && ! in_subtree "$old_ci_cg" "$outer13" && ! in_subtree "$old_ce_cg" "$outer13" \
     && [ "$rc_md" = "0" ] && [ "$md_lines" = "0" ] && [ "$l14md" = "0" ]; then
    record whole-hook-old-red-and-md-controls 1 "old_launches=$l14old both outside outer; md_markers=$md_lines md_launches=$l14md"
  else
    record whole-hook-old-red-and-md-controls 0 "rc_old=$rc_old l14old=$l14old old_ci=$old_ci_cg old_ce=$old_ce_cg rc_md=$rc_md md_lines=$md_lines l14md=$l14md"
  fi

  printf 'memory-cap-host: %s/%s passed, %s/%s failed, 0/%s NOT-RUN\n' \
    "$passed" "$TOTAL" "$failed" "$TOTAL" "$TOTAL"
  [ "$failed" -eq 0 ] || exit 1
  [ "$passed" -eq "$TOTAL" ] || {
    echo "memory-cap-host: CONTROL FAILED: passed $passed != expected $TOTAL" >&2
    exit 2
  }
''

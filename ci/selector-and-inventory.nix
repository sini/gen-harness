# Checks `error-plane-runner.py` CLI selectors (`--select`, `--select-path`, joined-name
# collision refusal, missing target refusal, positional offline `ref` preserved) using stub `nix`.
{ ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      checks.selector-and-inventory =
        pkgs.runCommand "gen-harness-selector-and-inventory"
          {
            runner = ../error-plane-runner.py;
          }
          ''
            set -u
            P=${pkgs.python3}/bin/python3
            cat > nix <<'EOF'
            #!${pkgs.runtimeShell}
            if [ "$1" = "--version" ]; then
              echo "nix (Nix) 2.36.0"
              exit 0
            fi
            if [ "$1" = "eval" ]; then
              if [ -n "''${GEN_CELL:-}" ]; then
                echo "boom" >&2
                exit 1
              fi
              cat <<'JSON'
            {"declared":true,"cells":[
              {"path":["s1","test-a"],"error":true,"msg":"boom"},
              {"path":["s1","test-b"],"error":true,"msg":"boom"},
              {"path":["a.b","test-c"],"error":true,"msg":"boom"},
              {"path":["a","b.test-c"],"error":true,"msg":"boom"}
            ]}
            JSON
              exit 0
            fi
            exit 3
            EOF
            chmod +x nix
            export PATH="$PWD:$PATH"

            # 1. Suite select with positional offline ref preserved
            $P "$runner" "$PWD" "path:/offline/ref" --select s1 > s1.out 2>&1 || { cat s1.out; exit 1; }
            ${pkgs.gnugrep}/bin/grep -q "2/2 successful" s1.out || { cat s1.out; exit 1; }

            # 2. Exact `--select-path` disambiguates `["a.b","test-c"]` vs `["a","b.test-c"]`
            $P "$runner" "$PWD" --select-path '["a.b","test-c"]' > exact.out 2>&1 || { cat exact.out; exit 1; }
            ${pkgs.gnugrep}/bin/grep -q "1/1 successful" exact.out || { cat exact.out; exit 1; }

            # 3. Direct `--select a.b.test-c` refuses joined-name collision (2 distinct tuple hits)
            rc=0
            $P "$runner" "$PWD" --select a.b.test-c > amb.out 2>&1 || rc=$?
            [ "$rc" -eq 1 ] || { echo "expected rc 1 on ambiguity, got $rc"; exit 1; }
            ${pkgs.gnugrep}/bin/grep -q "REFUSED: error target 'a.b.test-c' is ambiguous" amb.out || { cat amb.out; exit 1; }

            # 4. Missing target refusal (never 0/0)
            rc=0
            $P "$runner" "$PWD" --select missing > miss.out 2>&1 || rc=$?
            [ "$rc" -eq 1 ] || { echo "expected rc 1 on missing, got $rc"; exit 1; }
            ${pkgs.gnugrep}/bin/grep -q "REFUSED: error target 'missing' matched 0 cells" miss.out || { cat miss.out; exit 1; }

            echo "selector-and-inventory: 4 arms" > $out
          '';
    };
}

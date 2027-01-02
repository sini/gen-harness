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

            # 5. `errmsg` internal-json framing: ignores trailing level-1 warning, preserves embedded error:/warning text, Lix fallback, rejects wrong error
            $P - "$runner" <<'PY'
            import importlib.util, json, re, sys
            spec = importlib.util.spec_from_file_location("epr", sys.argv[1])
            epr = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(epr)

            trailing_warn = (
                '@nix ' + json.dumps({"action": "msg", "level": 0, "raw_msg": "real error: \"bad\"\n- line2", "msg": "ignored"}) + "\n"
                + '@nix ' + json.dumps({"action": "msg", "level": 1, "raw_msg": "trailing eval warning", "msg": "evaluation warning: trailing"}) + "\n"
            )
            got1 = epr.errmsg(trailing_warn)
            assert re.search(r'^real error: "bad"\n- line2$', got1), repr(got1)
            assert not re.search(r'trailing', got1), repr(got1)

            authored_warn = '@nix ' + json.dumps({"action": "msg", "level": 0, "raw_msg": "evaluation warning: authored\nerror: inner"}) + "\n"
            got2 = epr.errmsg(authored_warn)
            assert re.search(r'^evaluation warning: authored\nerror: inner$', got2), repr(got2)

            lix_fallback = '@nix ' + json.dumps({"action": "msg", "level": 0, "msg": "\x1b[31;1merror:\u001b[0m\n       \x1b[31;1merror:\x1b[0m inner: val\n       - line2\n       embedded error: keep"}) + "\n"
            got3 = epr.errmsg(lix_fallback)
            assert re.search(r'^inner: val\n- line2\nembedded error: keep$', got3), repr(got3)
            assert not re.search(r'^wrong$', got3), repr(got3)

            # Planted incorrect-warning-match controls: structured warning-only, malformed, or non-object @nix stream must return None (never match '^$' or '.*')
            warn_only = '@nix ' + json.dumps({"action": "msg", "level": 1, "raw_msg": "should not match", "msg": "error: fake"}) + "\n"
            assert epr.errmsg(warn_only) is None, repr(epr.errmsg(warn_only))
            malformed = '@nix {bad json\nerror: fake fallback\n'
            assert epr.errmsg(malformed) is None, repr(epr.errmsg(malformed))
            non_obj = '@nix 123\n@nix ["x"]\nerror: fake fallback\n'
            assert epr.errmsg(non_obj) is None, repr(epr.errmsg(non_obj))

            # Genuine empty raw_msg at level 0 returns "" (distinct from None)
            empty_err = '@nix ' + json.dumps({"action": "msg", "level": 0, "raw_msg": ""}) + "\n"
            assert epr.errmsg(empty_err) == "", repr(epr.errmsg(empty_err))
            PY

            # Runner refuses regex-bearing expectedError ('^$' / '.*') on missing structured level-0 error
            cat > nix <<'EOF'
            #!${pkgs.runtimeShell}
            if [ "$1" = "--version" ]; then echo "nix (Nix) 2.36.0"; exit 0; fi
            if [ "$1" = "eval" ]; then
              if [ -n "''${GEN_CELL:-}" ]; then
                echo '@nix {"action":"msg","level":1,"raw_msg":"only warning"}' >&2
                exit 1
              fi
              echo '{"declared":true,"cells":[{"path":["s1","test-empty-re"],"error":true,"msg":"^$"},{"path":["s1","test-any-re"],"error":true,"msg":".*"}]}'
              exit 0
            fi
            exit 3
            EOF
            chmod +x nix
            rc=0
            $P "$runner" "$PWD" > warn_refuse.out 2>&1 || rc=$?
            [ "$rc" -eq 1 ] || { echo "expected rc 1 on missing structured error, got $rc"; cat warn_refuse.out; exit 1; }
            ${pkgs.gnugrep}/bin/grep -q "<missing structured level-0 error>" warn_refuse.out || { cat warn_refuse.out; exit 1; }

            echo "selector-and-inventory: 5 arms" > $out
          '';
    };
}

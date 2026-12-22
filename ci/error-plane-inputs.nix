# `checks.tests-error`'s INPUT COPY guard as a flake CHECK (den-hoag-e7oa1): `error-plane-inputs.py`,
# the shipped script, over fixture locks. A re-pinned node left on the outer store is green and only
# slow inside the real check, so its refusal is held here, where a hosted run can see it.
#
# Arms, each read by exit status AND text:
#   all re-pinned               -> 0, each re-pinned path is INDIR/<basename> (`dir` kept, a shared
#                                  tree one copy), an authored off-store `path` node and a github
#                                  node untouched
#   one re-pinned node skipped  -> 1, REFUSED naming that node and no other
#   an authored store `path`    -> 1, REFUSED naming it: the refusal reads the file, not the map
{ ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      sd = builtins.storeDir;
      lockFx = builtins.toJSON {
        version = 7;
        root = "root";
        nodes = {
          root.inputs = {
            a = "a";
            b = "b";
            c = "c";
            gh = "gh";
            local = "local";
          };
          a.locked = {
            type = "path";
            path = "${sd}/aaa-source";
            narHash = "sha256-a";
            dir = "sub";
          };
          b.locked = {
            type = "path";
            path = "${sd}/bbb-source";
            narHash = "sha256-b";
          };
          c.locked = {
            type = "path";
            path = "${sd}/aaa-source";
            narHash = "sha256-a";
          };
          gh.locked = {
            type = "github";
            owner = "o";
            repo = "r";
            rev = "0000000000000000000000000000000000000000";
            narHash = "sha256-g";
          };
          local.locked = {
            type = "path";
            path = "/elsewhere/tree";
            narHash = "sha256-l";
          };
        };
      };
      all = builtins.toJSON {
        a = "${sd}/aaa-source";
        b = "${sd}/bbb-source";
        c = "${sd}/aaa-source";
      };
      skipB = builtins.toJSON {
        a = "${sd}/aaa-source";
        c = "${sd}/aaa-source";
      };
    in
    {
      checks.error-plane-inputs =
        pkgs.runCommand "gen-harness-error-plane-inputs"
          {
            inherit lockFx all skipB;
            passAsFile = [
              "lockFx"
              "all"
              "skipB"
            ];
          }
          ''
            set -u
            P="${pkgs.python3}/bin/python3 ${../error-plane-inputs.py}"
            J=${pkgs.jq}/bin/jq
            G=${pkgs.gnugrep}/bin/grep
            IN=$PWD/in
            # run <arm> <map file> <want-rc> <stderr-regex, or "" for none> — on a fresh copy of $src.
            run() {
              local arm=$1 rc=0
              cp "$src" "$arm.lock"
              $P "$arm.lock" "$2" "$IN" ${sd} > "$arm.out" 2> "$arm.err" || rc=$?
              cat "$arm.out" "$arm.err"
              [ "$rc" = "$3" ] || { echo "ARM $arm: rc $rc, wanted $3"; exit 1; }
              if [ -z "$4" ]; then
                [ ! -s "$arm.err" ] || { echo "ARM $arm: stderr not empty"; exit 1; }
              else
                $G -Eq "$4" "$arm.err" || { echo "ARM $arm: stderr lacks /$4/"; exit 1; }
              fi
            }
            is() { [ "$($J -r "$2" "$1.lock")" = "$3" ] || { echo "ARM $1: $2 is not $3"; exit 1; }; }

            src=$lockFxPath
            run all "$allPath" 0 ""
            $G -qx "error plane: 3 re-pinned nodes read 2 input trees under $IN" all.out || { echo "ARM all: no copy line"; exit 1; }
            is all .nodes.a.locked.path "$IN/aaa-source"
            is all .nodes.a.locked.dir sub
            is all .nodes.a.locked.narHash sha256-a
            is all .nodes.b.locked.path "$IN/bbb-source"
            is all .nodes.c.locked.path "$IN/aaa-source"
            is all .nodes.local.locked.path /elsewhere/tree
            is all .nodes.gh.locked.type github

            run skip "$skipBPath" 1 '^error plane: REFUSED: `b` still reads a `path` input under ${sd}, not its copy under '
            if $G -q '`a`\|`c`\|`local`' skip.err; then echo "ARM skip: names a node it should not"; exit 1; fi

            $J '.nodes.local.locked.path = "${sd}/lll-source"' "$lockFxPath" > authored.json
            src=authored.json
            run authored "$allPath" 1 '^error plane: REFUSED: `local` still reads '
            echo "error-plane-inputs: 3 arms" > $out
          '';
    };
}

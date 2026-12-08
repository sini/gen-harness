# Wires `agents-md-citations`'s ANCHORED-COORDINATE arms into THIS repository's checks: the
# occurrence predicate (default) against the opt-in binder predicate (`anchorAtBinder`), each run
# as the SHIPPED builder text over a fixture root, the way `agents-md-sheet-arms.nix` runs the
# declaration arms.
#
# The two drifted spans are synthetic twins of measured false greens. `mult.nix:2:common_dir` is
# MULTIPLICITY: the binding moved down a line and a use of the same name landed on the cited line.
# `range.nix:5-8:parent` is a MOVED RANGE: the binding moved up three lines and line 5 still holds
# the word (`p = config.k.parent;`). Under the occurrence predicate both are indistinguishable from
# an honest use-site citation, which is why that predicate keeps them green and why the binder
# predicate is opt-in.
#
# Arms, each read by exit status AND text:
#   binder,     multiplicity drift      -> 1, binder-not-on-line naming the binder at line 3
#   binder,     moved-range drift       -> 1, binder-not-on-line naming the binder at line 2
#   binder,     correct citations       -> 0
#   default,    the same two spans      -> 0, today's class kept
#   default,    anchor absent from line -> 1, anchor-not-on-line
{ inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      mult = pkgs.writeText "mult.nix" ''
        {
          check = "test -d $common_dir";
          common_dir = "/x";
        }
      '';
      range = pkgs.writeText "range.nix" ''
        {
          parent = k: {
            a = 1;
            b = 2;
            p = config.k.parent;
            c = 3;
          };
        }
      '';
      fixture =
        arm: rows:
        pkgs.runCommand "agents-md-span-arm-${arm}"
          {
            sheet = pkgs.writeText "AGENTS.md" ''
              # Fixture sheet

              ## Citations

              <!-- gen-citations:begin -->

              ${pkgs.lib.concatMapStrings (r: "- row `${r}`\n") rows}
              <!-- gen-citations:end -->
            '';
          }
          ''
            mkdir $out
            cp ${mult} $out/mult.nix
            cp ${range} $out/range.nix
            cp $sheet $out/AGENTS.md
          '';
      # The occurrence arms pass no flag, so they pin the DEFAULT, not merely the `false` arm.
      builder =
        flag: root:
        pkgs.writeText "agents-md-span-arm"
          (inputs.gen-harness.lib.checks.agentsMdCitations (
            {
              inherit pkgs root;
              name = "gen-harness";
            }
            // flag
          )).buildCommand;
      binder = builder { anchorAtBinder = true; };
      occurrence = builder { };
      drifted = [
        "mult.nix:2:common_dir"
        "range.nix:5-8:parent"
      ];
      roots = {
        bMult = fixture "binder-mult" [ "mult.nix:2:common_dir" ];
        bRange = fixture "binder-range" [ "range.nix:5-8:parent" ];
        bOk = fixture "binder-ok" [
          "mult.nix:3:common_dir"
          "range.nix:2-7:parent"
          "range.nix:parent"
        ];
        oDrift = fixture "occurrence-drift" drifted;
        oAbsent = fixture "occurrence-absent" [ "range.nix:4:parent" ];
      };
    in
    {
      checks.agents-md-span-arms =
        pkgs.runCommand "gen-harness-agents-md-span-arms"
          (
            roots
            // {
              bMultB = binder roots.bMult;
              bRangeB = binder roots.bRange;
              bOkB = binder roots.bOk;
              oDriftB = occurrence roots.oDrift;
              oAbsentB = occurrence roots.oAbsent;
            }
          )
          ''
            arm() { # <name> <builder> <root> <want-rc> <want-fixed-text>
              rc=0
              root="$3" sheetDeclared=owed out="$PWD/$1.done" \
                ${pkgs.bash}/bin/bash -eu -o pipefail "$2" > "$1.out" 2>&1 || rc=$?
              cat "$1.out"
              [ "$rc" = "$4" ] || { echo "ARM $1: rc $rc, wanted $4"; exit 1; }
              grep -Fq -- "$5" "$1.out" || { echo "ARM $1: output lacks '$5'"; exit 1; }
            }
            arm binder-mult "$bMultB" "$bMult" 1 'mult.nix:2:common_dir(binder-not-on-line;anchor-at:3)'
            arm binder-range "$bRangeB" "$bRange" 1 'range.nix:5-8:parent(binder-not-on-line;anchor-at:2)'
            arm binder-ok "$bOkB" "$bOk" 0 'anchors=1 '
            grep -Fq 'acoords=2' binder-ok.out || { echo "ARM binder-ok: the two anchored coordinates were not classified"; exit 1; }
            arm occurrence-drift "$oDriftB" "$oDrift" 0 'acoords=2'
            arm occurrence-absent "$oAbsentB" "$oAbsent" 1 'range.nix:4:parent(anchor-not-on-line;anchor-at:2,5)'
            echo "agents-md-span-arms: 5 arms" > $out
          '';
    };
}

# Wires the commit hook's gating oracle into THIS repository's checks
# (den-hoag-commit-hook-stash-shared-checkout-ddjy2). The subject is the shipped construction,
# reached through the published `lib.stagedCommitHook` — the same file `flakeModule.nix` installs —
# built over a config of two probe hooks and one declared chained command. The cells are
# `staged-commit-hook-oracle.sh`; this derivation holds their COUNT, with equality, because a run
# that silently collects fewer cells reads exactly like a green.
#
# The two closure cells are held here rather than in the script: the GC root covers the hook
# derivation, so the hook's closure must hold the pre-commit package and the config it names, or a
# collection leaves the slot exec'ing a dead path (den-hoag-z72's class).
{ inputs, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      cells = 58;
      witness = pkgs.writeShellScript "witness" ''
        sha256sum "$ORACLE_REPO/u.txt" | cut -c1-64 > "$ORACLE_WORK/in-window.sha"
        if [ -s "$ORACLE_WORK/target" ]; then echo late >> "$ORACLE_REPO/$(cat "$ORACLE_WORK/target")"; fi
      '';
      noBad = pkgs.writeShellScript "no-bad" ''! grep -l BAD "$@"'';
      config = pkgs.writeText "staged-commit-hook-oracle-config.yaml" ''
        repos:
          - repo: local
            hooks:
              - {id: no-bad, name: no-bad, entry: ${noBad}, language: unsupported, files: '^c\.txt$'}
              - {id: witness, name: witness, entry: ${witness}, language: unsupported, always_run: true, pass_filenames: false}
      '';
      package = pkgs.pre-commit;
      staged = inputs.gen-harness.lib.stagedCommitHook {
        inherit pkgs package;
        configFile = config;
        rev = null;
        chained = [ "chain.sh" ];
        postCommit = [
          "post-fail.sh"
          "post.sh"
        ];
        prePush = [ "push.sh" ];
      };
      # The same construction with nothing declared for the two further slots: its writer removes
      # the slots the first one wrote.
      bare = inputs.gen-harness.lib.stagedCommitHook {
        inherit pkgs package;
        configFile = config;
        rev = null;
      };
      # The writer GUARDED by a flake revision: the commit the oracle's `own` fixture makes with
      # fixed identity and dates. Nothing declared for the two further slots, so unguarded it would
      # delete a foreign repository's gen-harness slots, as it did den-ag-design's (den-hoag-0f5jl).
      guardRev = "fa112403776aa287cb69a1c9ff356dbfe93f1bde";
      guarded = inputs.gen-harness.lib.stagedCommitHook {
        inherit pkgs package;
        configFile = config;
        rev = guardRev;
      };
      # Two revisions of one repository declaring different chained commands: the fixed commits
      # the oracle's `per` fixture makes on branches `a` and `b`.
      revA = "87b885812271b55d9a40a36f1f7a74d780e5eb02";
      revB = "005947d9cc224b242ca68a7dae3e76c0bf868354";
      # Their parent, `main` in the main checkout.
      revBase = "6ad21aba049b604608903c6503415972bf4f113e";
      perRev =
        rev: chained:
        inputs.gen-harness.lib.stagedCommitHook {
          inherit
            pkgs
            package
            rev
            chained
            ;
          configFile = config;
        };
      closure = pkgs.closureInfo { rootPaths = [ staged.hook ]; };
    in
    {
      checks.staged-commit-hook =
        pkgs.runCommand "gen-harness-staged-commit-hook-cells"
          {
            nativeBuildInputs = [
              pkgs.git
              package
            ];
            HOOK = staged.hook;
            SLOT = staged.slot;
            INSTALL = staged.install;
            POST_HOOK = staged.postCommitHook;
            PUSH_HOOK = staged.prePushHook;
            INSTALL_BARE = bare.install;
            GUARD_INSTALL = guarded.install;
            GUARD_HOOK = guarded.hook;
            GUARD_REV = guardRev;
            INSTALL_A = (perRev revA [ "a.sh" ]).install;
            INSTALL_B = (perRev revB [ "b.sh" ]).install;
            REV_A = revA;
            REV_B = revB;
            HOOK_A = (perRev revA [ "a.sh" ]).hook;
            # A dirty entry at revA declaring b, and a third writer at revB declaring a.
            INSTALL_A_DIRTY_B = (perRev revA [ "b.sh" ]).install;
            INSTALL_B_DECLARES_A = (perRev revB [ "a.sh" ]).install;
            # A second dirty entry at revA, declaring both; and a clean entry at the main checkout.
            INSTALL_A_DIRTY_AB =
              (perRev revA [
                "a.sh"
                "b.sh"
              ]).install;
            INSTALL_BASE_A = (perRev revBase [ "a.sh" ]).install;
          }
          ''
            rc=0
            bash ${./staged-commit-hook-oracle.sh} > cells.out 2>&1 || rc=$?
            held() { if grep -qxF "$1" ${closure}/store-paths; then echo "PASS $2"; else echo "FAIL $2: $1 not in the hook's closure"; rc=1; fi; }
            held ${package} hook-closure-holds-package >> cells.out
            held ${config} hook-closure-holds-config >> cells.out
            cat cells.out
            n=$(grep -c '^PASS ' cells.out || true)
            [ "$rc" = 0 ] || { echo "staged-commit-hook: a cell failed"; exit 1; }
            [ "$n" = ${toString cells} ] || { echo "staged-commit-hook: collected $n cells, want exactly ${toString cells}"; exit 1; }
            echo "staged-commit-hook: ${toString cells} cells" > $out
          '';
    };
}

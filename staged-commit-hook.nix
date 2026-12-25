# `stagedCommitHook` — the commit hook every `mkCi` consumer and the hub install, from one
# definition (den-hoag-commit-hook-stash-shared-checkout-ddjy2). `flakeModule.nix` imports this
# file for its devshell, and `flake.nix` publishes the same file, the `readRootsGuard` pattern: the
# hub's hook and a consumer's are the same construction by import, not by discipline.
#
# ★ WHY THE HOOK IS NOT pre-commit's OWN SHIM. For a normal commit `pre-commit run` stashes: it
# writes every unstaged tracked change to a patch, runs `git checkout -- .` over the WHOLE
# checkout, runs the hooks and re-applies. In a checkout several writers share, every other
# writer's unstaged edit is absent from disk for the length of the hooks, and a write that lands
# inside that window is lost on the rollback path. The stash is pre-commit's own
# (`stash = not args.all_files and not args.files`), with no setting above it, and `--files` stops
# it only by judging the working tree instead of the commit. So this is a construction: the hooks
# run in an EXPORT of the tree the commit records, and the shared checkout is only read.
#
# `{ pkgs, package, configFile, rev, chained ? [ ], wholeTree ? null, citationCheck ? null, postCommit ? [ ], prePush ? [ ] }`
#   -> `{ hook; slot; install; postCommitHook; prePushHook; }`:
#   rev      the commit the devshell's flake was built from, or `null`. The writer touches the
#            hooks of the repository under the cwd only when that repository holds `rev`, so a
#            devshell entered from inside another repository writes nothing there (one stderr line
#            names both). `null` writes unguarded, for a caller with no flake revision; it has no
#            default, so every caller states which it is.
#   hook     the hook script, a store derivation. It names `package` and `configFile` by store
#            path, so its closure holds both and one GC root on it keeps the hook runnable.
#   slot     what the shared pre-commit slot holds: no declaration, only a dispatch to the hook
#            the committing worktree last installed (`slot` below).
#   install  the slot writer, run at devshell entry (stderr only). It roots `hook` in this
#            worktree's own git dir as well as in the common dir.
#   chained  worktree-relative executables run BEFORE the export, in the real checkout with
#            git's hook environment intact (so `GIT_INDEX_FILE` still names the recorded tree), and
#            a non-zero exit refuses the commit. The declared home of a command a consumer used to
#            prepend to the slot by hand, which the writer below would otherwise erase. Each must
#            only read the checkout. In all three slots a declared command the committing revision
#            does not carry is skipped and named, and one it carries that the disk lacks refuses
#            (`presentFn` below).
#   wholeTree  the `files` regexes of the hooks that read the WHOLE tree rather than the files they
#            are handed (`pass_filenames = false`, or `always_run`, which is `""`). A commit whose
#            staged paths match none of them exports only the staged files. `null` (the default)
#            exports the whole tree on every commit, as before.
#   citationCheck  optional executable run in the full export for staged Markdown or Nix paths.
#   postCommit  worktree-relative executables run, in order, after every commit, in the real checkout.
#            Each runs even when an earlier one failed; git ignores a post-commit hook's status, so a
#            failure is reported on stderr and nothing more. The declared home of a hook that
#            records what a commit left behind.
#   prePush  worktree-relative executables run before every push, in the real checkout, each with
#            git's arguments (remote name, URL) and the same ref lines on stdin. The first non-zero
#            exit refuses the push.
#   postCommitHook, prePushHook  the slot scripts, `null` when nothing is declared for the slot.
#
# The two further slots are written, compared and removed by the same writer: a declared slot is
# written whole at devshell entry; a slot this writer wrote that is no longer declared is removed;
# a slot it did not write is left in place and named.
#
# ★ WHY THE EXPORT IS SPARSE WHEN IT CAN BE. A full export writes every tracked file. Measured on
# den-ag-design (721,158 files, 4.2 GB): about 29 s per commit for `checkout-index -a`, against 2.8 s
# sparse, for a commit touching one file. A files-scoped hook is handed only staged paths, so only
# those need to exist. The rest are marked `skip-worktree`, which keeps them out of
# `git diff` / `status`: pre-commit still finds nothing unstaged to stash. A hook that reads beyond
# the paths it is handed must declare `pass_filenames = false` or `always_run`, which puts it in
# `wholeTree`.
{
  pkgs,
  package,
  configFile,
  rev,
  chained ? [ ],
  wholeTree ? null,
  citationCheck ? null,
  postCommit ? [ ],
  prePush ? [ ],
}:
let
  marker = "# gen-harness: staged-tree commit hook";
  inherit (pkgs.lib)
    escapeShellArg
    concatMapStrings
    optionalString
    getExe
    makeBinPath
    ;
  git = getExe pkgs.git;
  slotMarker = slot: "# gen-harness: ${slot} hook";
  # ★ THE SLOTS ARE SHARED, THE DECLARATIONS ARE PER REVISION. Every linked worktree runs the one
  # common-dir slot, written by whichever worktree last entered its devshell, so a declared command
  # can be one the committing revision never carried: running it there refused every commit on every
  # other branch (den-ag-design, 2026-11-11, two minutes). Presence is judged by the REVISION, never
  # by the disk, so a gate cannot fail open by going missing:
  #   on disk                                    run it; its exit is the verdict
  #   in the recorded tree or HEAD, not on disk  refuse: a tracked gate is missing, or this commit
  #                                              deletes it (deleting a gate is a deliberate act)
  #   in neither                                 skip, named: this revision does not carry it
  presentFn = ''
    gen_harness_present() {
      if [ -e "$top/$1" ]; then return 0; fi
      if git -C "$top" ls-files --error-unmatch -- "$1" >/dev/null 2>&1 \
        || git -C "$top" cat-file -e "HEAD:$1" 2>/dev/null; then
        echo "gen-harness: refused: $1 is declared and tracked in this revision but missing from the worktree, or this commit deletes it. Restore it (git checkout HEAD -- $1), or delete it past the gate deliberately." >&2
        return 2
      fi
      echo "gen-harness: skipped $1: this revision does not carry it." >&2
      return 1
    }
  '';
  # One declared command: run it when the revision carries it, else skip or refuse (`presentFn`).
  # `onRefuse` is what a refusal does in the slot; `run` is the invocation.
  runDeclared =
    { onRefuse, run }:
    c: ''
      p=0; gen_harness_present ${escapeShellArg c} || p=$?
      case $p in
        0) ${run c} ;;
        1) ;;
        *) ${onRefuse} ;;
      esac
    '';

  postCommitHook =
    if postCommit == [ ] then
      null
    else
      pkgs.writeShellScript "gen-harness-post-commit-hook" ''
        ${slotMarker "post-commit"} — runs the declared post-commit commands in the real checkout.
        set -uo pipefail
        top=$(git rev-parse --show-toplevel)
        ${presentFn}
        rc=0
        ${concatMapStrings (runDeclared {
          onRefuse = "rc=1";
          run =
            c:
            ''"$top"/${escapeShellArg c} || { rc=$?; echo "gen-harness: post-commit command ${escapeShellArg c} failed (exit $rc)" >&2; }'';
        }) postCommit}
        exit "$rc"
      '';

  prePushHook =
    if prePush == [ ] then
      null
    else
      pkgs.writeShellScript "gen-harness-pre-push-hook" ''
        ${slotMarker "pre-push"} — runs the declared pre-push commands in the real checkout.
        set -euo pipefail
        top=$(git rev-parse --show-toplevel)
        # git hands the ref lines once, on stdin; every command reads the same lines.
        refs=$(mktemp "''${TMPDIR:-/tmp}/gen-harness-pre-push.XXXXXX")
        trap 'rm -f "$refs"' EXIT
        cat > "$refs"
        ${presentFn}
        ${concatMapStrings (runDeclared {
          onRefuse = "exit 1";
          run = c: ''"$top"/${escapeShellArg c} "$@" < "$refs"'';
        }) prePush}
      '';

  hook = pkgs.writeShellScript "gen-harness-staged-commit-hook" ''
    ${marker} — runs the pre-commit hooks against the STAGED tree, exported to a throwaway
    # repository; never stashes, checks out or rewrites the working tree.
    set -euo pipefail
    top=$(git rev-parse --show-toplevel)
    ${optionalString (chained != [ ]) presentFn}
    ${concatMapStrings (runDeclared {
      onRefuse = "exit 1";
      run = c: ''"$top"/${escapeShellArg c}'';
    }) chained}
    # The tree `git commit` is about to record. `write-tree` honours GIT_INDEX_FILE, which git
    # points at a temporary index for `git commit -- <paths>` and `git commit -a`.
    tree=$(git write-tree)
    head=$(git rev-parse -q --verify HEAD || true)
    objects=$(git rev-parse --path-format=absolute --git-common-dir)/objects
    export_dir=$(mktemp -d "''${TMPDIR:-/tmp}/gen-harness-staged.XXXXXX")
    trap 'rm -rf "$export_dir"' EXIT
    trap 'exit 1' HUP INT TERM
    # Everything below addresses the export; nothing inherited from the hook environment may point
    # back at the checkout.
    unset GIT_INDEX_FILE GIT_DIR GIT_WORK_TREE GIT_PREFIX GIT_COMMON_DIR GIT_OBJECT_DIRECTORY
    cd "$export_dir"
    git init -q
    printf '%s\n' "$objects" > .git/objects/info/alternates
    if [ -n "$head" ]; then git update-ref HEAD "$head"; fi
    git read-tree "$tree"
    ${optionalString (citationCheck != null) ''
      # The old side of a rename or deletion can invalidate a citation too.
      citations=0
      git diff --cached --quiet --no-renames -- '*.md' '*.nix' || citations=$?
      if [ "$citations" -gt 1 ]; then exit "$citations"; fi
    ''}
    ${
      if wholeTree == null then
        ''
          git checkout-index -a
        ''
      else
        ''
          # Staged paths that exist in the recorded tree: deletions have no index entry to check out.
          staged=$(mktemp "''${TMPDIR:-/tmp}/gen-harness-staged-paths.XXXXXX")
          trap 'rm -rf "$export_dir" "$staged"' EXIT
          full=${if citationCheck == null then "0" else "$citations"}
          if [ -z "$head" ]; then
            full=1
          else
            git diff --cached --name-only -z --no-renames --diff-filter=d HEAD > "$staged"
            # Any staged path a whole-tree hook would fire on needs the whole tree. An empty pattern
            # (`always_run`, or a hook with no `files`) matches every commit. A pattern grep cannot
            # compile errs toward the full export.
            for pattern in ${concatMapStrings (p: escapeShellArg p + " ") wholeTree}; do
              if [ -z "$pattern" ]; then full=1; break; fi
              rc=0
              tr '\0' '\n' < "$staged" | ${pkgs.gnugrep}/bin/grep -qE -- "$pattern" || rc=$?
              if [ "$rc" -ne 1 ]; then full=1; break; fi
            done
          fi
          if [ "$full" -eq 1 ]; then
            git checkout-index -a
          else
            git ls-files -z | git update-index -z --skip-worktree --stdin
            if [ -s "$staged" ]; then
              git update-index -z --no-skip-worktree --stdin < "$staged"
              git checkout-index -z --stdin < "$staged"
            fi
          fi
        ''
    }
    ${optionalString (citationCheck != null) ''
      if [ "$citations" = 1 ]; then ${citationCheck}; fi
    ''}
    # In the export the working tree IS the index, so pre-commit's stash finds nothing to stash and
    # its file list is `diff --staged` against HEAD: exactly the commit's content. A fixer's rewrite
    # lands in the export and is discarded, so it refuses ("files were modified by this hook") and
    # the author formats their own tree.
    # NOT `exec`: exec replaces this shell, the EXIT trap never fires, and every commit leaks a
    # full copy of the tree into TMPDIR.
    ${getExe package} run --config ${configFile} --hook-stage pre-commit
  '';

  # ★ THE SLOT HOLDS NO DECLARATION. Every linked worktree runs the one common-dir slot, so a slot
  # that baked its writer's `chained` and `configFile` ran the LAST-ENTERED worktree's commands on
  # every branch (den-hoag-hook-decl-per-revision-ccwc3). The writer also roots its hook in the
  # entering worktree's OWN git dir (`gen-harness-pre-commit-worktree`; the main checkout's git dir
  # is the common dir, hence a name apart from the common root), and the slot runs the committing
  # worktree's own. That is the hook its last devshell entry BY THIS CONSTRUCTION built, from
  # whatever tree it was entered with: keyed by the worktree, never by a sha another worktree can
  # share. A worktree never entered runs the common-dir hook, the last one written, as before. It
  # keeps `marker`, so an older writer still recognises and replaces it. An entry by an older writer
  # bakes the slot and leaves the worktree's own root, so once a newer writer re-installs this slot,
  # that worktree runs its last entry by this construction until it re-enters; this ends once every
  # live pin carries this writer.
  slot = pkgs.writeShellScript "gen-harness-pre-commit-slot" ''
    ${marker} — dispatches to the hook the committing worktree installed.
    set -uo pipefail
    own=$(git rev-parse --absolute-git-dir)/gen-harness-pre-commit-worktree
    if [ -x "$own" ]; then exec "$own" "$@"; fi
    exec "$(git rev-parse --path-format=absolute --git-common-dir)/gen-harness-pre-commit" "$@"
  '';

  install = pkgs.writeShellScript "gen-harness-install-commit-hook" ''
    set -euo pipefail
    export PATH=${
      makeBinPath [
        pkgs.coreutils
        pkgs.diffutils
        pkgs.gnugrep
      ]
    }:$PATH
    # GUARDED against running with no repository underfoot (a tarball checkout, a sandboxed build):
    # unguarded, `rev-parse` fails and the devshell entrypoint's `set -euo pipefail` aborts entry.
    common_dir=$(${git} rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || exit 0
    ${optionalString (rev != null) ''
      # ★ THE TARGET IS THE FLAKE'S OWN REPOSITORY, NOT THE CWD'S. `nix develop <other>/ci` run from
      # inside this repository's checkout would otherwise write <other>'s hooks here, and remove the
      # slots this repository declared (den-hoag-0f5jl: three occurrences). `PRJ_ROOT` cannot tell
      # them apart: devshell sets it to `$PWD` under `nix develop`. The flake's revision can: every
      # checkout and linked worktree of the flake's repository shares the objects that hold it.
      if ! ${git} cat-file -e ${escapeShellArg "${rev}^{commit}"} 2>/dev/null; then
        echo "gen-harness: NOT touching hooks: $(${git} rev-parse --show-toplevel) does not hold this devshell's flake revision ${
          if rev == "" then "(none: the flake has no git revision)" else rev
        }, so it is another repository. Enter the devshell from the flake's own checkout." >&2
        exit 0
      fi
    ''}
    hooks=$common_dir/hooks
    slot=$hooks/pre-commit
    mkdir -p "$hooks"

    # The hook's closure, `package` and `configFile` with it, stays alive while the checkout does.
    nix-store --add-root "$common_dir/gen-harness-pre-commit" --indirect --realise ${hook} >/dev/null
    # One root per worktree, replaced on re-entry; it goes with the worktree's git dir.
    nix-store --add-root "$(${git} rev-parse --absolute-git-dir)/gen-harness-pre-commit-worktree" --indirect --realise ${hook} >/dev/null

    # Written at the COMMON dir because worktrees share hooks: one slot serves every linked
    # worktree, which needs nothing materialised because the hook names its config by store path.
    # Via mktemp + `mv -f`, comparing first: a same-directory rename never truncates a file a
    # running interpreter is reading.
    if ! cmp -s ${slot} "$slot"; then
      if [ -e "$slot" ] && ! grep -qF ${escapeShellArg marker} "$slot"; then
        echo "gen-harness: NOT installing the commit hook: $slot was not written by gen-harness, so it is left in place. Move it aside and re-enter the devshell; a command it ran belongs in gen.ci.commitHook.chained."
      else
        tmp=$(mktemp "$hooks/.pre-commit.XXXXXX")
        cat ${slot} > "$tmp"
        chmod +x "$tmp"
        mv -f "$tmp" "$slot"
        echo "gen-harness: installed the staged-tree commit hook at $slot"
      fi
    fi

    ${concatMapStrings
      ({ slot, script }: ''
        slot=$hooks/${slot}
        ${
          if script == null then
            ''
              if [ -f "$slot" ] && grep -qF ${escapeShellArg (slotMarker slot)} "$slot"; then
                rm -f "$slot"
                echo "gen-harness: removed the ${slot} hook at $slot: nothing is declared for it any more."
              fi
            ''
          else
            ''
              nix-store --add-root "$common_dir/gen-harness-${slot}" --indirect --realise ${script} >/dev/null
              if ! cmp -s ${script} "$slot"; then
                if [ -e "$slot" ] && ! grep -qF ${escapeShellArg (slotMarker slot)} "$slot"; then
                  echo "gen-harness: NOT installing the ${slot} hook: $slot was not written by gen-harness, so it is left in place. Move it aside and re-enter the devshell; a command it ran belongs in its gen.ci.commitHook option."
                else
                  tmp=$(mktemp "$hooks/.${slot}.XXXXXX")
                  cat ${script} > "$tmp"
                  chmod +x "$tmp"
                  mv -f "$tmp" "$slot"
                  echo "gen-harness: installed the ${slot} hook at $slot"
                fi
              fi
            ''
        }
      '')
      [
        {
          slot = "post-commit";
          script = postCommitHook;
        }
        {
          slot = "pre-push";
          script = prePushHook;
        }
      ]
    }
  '';
in
{
  inherit
    hook
    slot
    install
    postCommitHook
    prePushHook
    ;
}

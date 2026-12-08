# The cells of `checks.staged-commit-hook` (`staged-commit-hook.nix`). Deterministic: no inotify and
# no timing — the hooks THEMSELVES observe and write the checkout inside the commit's own window.
# Env: SLOT (the shared slot's dispatch), HOOK, INSTALL, POST_HOOK and PUSH_HOOK (the shipped
# `stagedCommitHook` outputs, built with
# one chained, two post-commit and one pre-push command), INSTALL_BARE (the writer of the same
# construction with no post-commit or pre-push command declared), GUARD_INSTALL and GUARD_HOOK (the
# same construction guarded by the flake revision GUARD_REV, nothing declared for the further slots).
# Prints one PASS/FAIL line per cell; the caller holds the count.
set -uo pipefail
work=$(mktemp -d)
export HOME=$work/home PRE_COMMIT_HOME=$work/pc-cache GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$work/bin" "$work/tmp"
git config --global user.email o@x
git config --global user.name o
git config --global init.defaultBranch main
bash=$(command -v bash)
fail=0
cell() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2] want [$3]"; fail=1; fi; }

# nix-store is the daemon's; the sandbox has none. The stub records what the writer asked it to
# root, and links the root as the real `--add-root --indirect` does.
printf '#!%s\nprintf "%%s\\n" "$*" >> %s/nix-store.args\nln -sfn "$5" "$2"\n' "$bash" "$work" > "$work/bin/nix-store"
chmod +x "$work/bin/nix-store"
export PATH=$work/bin:$PATH

repo=$work/repo
mkdir -p "$repo"
cd "$repo" || exit 1
git init -q
export ORACLE_REPO=$repo ORACLE_WORK=$work
printf 'base\n' | tee u.txt w.txt c.txt > /dev/null
# The declared chained command: tracked, run in the real checkout before the export.
printf '#!%s\nif [ -e "$ORACLE_WORK/chain-refuse" ]; then echo CHAIN-REFUSED; exit 1; fi\n' "$bash" > chain.sh
chmod +x chain.sh
# The declared post-commit commands: the first always fails, the second records where it ran.
printf '#!%s\nexit 3\n' "$bash" > post-fail.sh
printf '#!%s\necho "$PWD $(git rev-parse HEAD)" >> "$ORACLE_WORK/post.log"\n' "$bash" > post.sh
# The declared pre-push command: records its arguments and stdin, refuses on a flag file.
printf '#!%s\necho "$*" > "$ORACLE_WORK/push.args"; cat > "$ORACLE_WORK/push.stdin"\nif [ -e "$ORACLE_WORK/push-refuse" ]; then echo PUSH-REFUSED; exit 1; fi\n' "$bash" > push.sh
chmod +x post-fail.sh post.sh push.sh
git add u.txt w.txt c.txt chain.sh post-fail.sh post.sh push.sh
git commit -qm base --no-verify
common=$(git rev-parse --path-format=absolute --git-common-dir)

# ── the writer, into an empty slot ──
"$INSTALL" > "$work/install.log" 2>&1
cmp -s "$SLOT" .git/hooks/pre-commit && r=same || r=differs
cell install-writes-the-slot "$r:$(readlink "$common/gen-harness-pre-commit"):$(readlink "$common/gen-harness-pre-commit-worktree")" "same:$HOOK:$HOOK"
cell install-gc-roots-the-hook "$(sed -n 1p "$work/nix-store.args")" "--add-root $common/gen-harness-pre-commit --indirect --realise $HOOK"
cell install-gc-roots-the-worktree-hook "$(sed -n 2p "$work/nix-store.args")" "--add-root $common/gen-harness-pre-commit-worktree --indirect --realise $HOOK"
cell install-gc-roots-the-slots "$(sed -n '3,4p' "$work/nix-store.args" | tr '\n' ' ')" "--add-root $common/gen-harness-post-commit --indirect --realise $POST_HOOK --add-root $common/gen-harness-pre-push --indirect --realise $PUSH_HOOK "
cmp -s "$POST_HOOK" .git/hooks/post-commit && r=same || r=differs
cell install-writes-post-commit "$r" same
cmp -s "$PUSH_HOOK" .git/hooks/pre-push && r=same || r=differs
cell install-writes-pre-push "$r" same
# A fresh repository gets exactly the declared slots and nothing else: no other hook, no leftover temp file.
cell install-writes-only-declared-slots "$(ls -A .git/hooks | grep -v '\.sample$' | tr '\n' ' ')" "post-commit pre-commit pre-push "
ino=$(stat -c %i .git/hooks/pre-commit)
"$INSTALL" > "$work/install2.log" 2>&1
cell install-compares-before-writing "$(stat -c %i .git/hooks/pre-commit)" "$ino"

# ── the writer leaves a foreign slot, and a post-checkout it did not write, in place ──
foreign=$work/foreign
mkdir -p "$foreign"
git -C "$foreign" init -q
printf '#!/bin/sh\n# someone else'"'"'s hook\nexit 0\n' > "$foreign/.git/hooks/pre-commit"
printf '#!/bin/sh\n# someone else'"'"'s post-checkout\n' > "$foreign/.git/hooks/post-checkout"
fsha=$(cat "$foreign/.git/hooks/pre-commit" "$foreign/.git/hooks/post-checkout" | sha256sum)
(cd "$foreign" && "$INSTALL") > "$work/install3.log" 2>&1
cell install-keeps-foreign-slot "$(grep -c 'NOT installing' "$work/install3.log")" 1
cell install-keeps-foreign-post-checkout "$(cat "$foreign/.git/hooks/pre-commit" "$foreign/.git/hooks/post-checkout" | sha256sum)" "$fsha"
foreign2=$work/foreign2
mkdir -p "$foreign2"
git -C "$foreign2" init -q
printf '#!/bin/sh\n# someone else'"'"'s post-commit\n' > "$foreign2/.git/hooks/post-commit"
f2sha=$(sha256sum < "$foreign2/.git/hooks/post-commit")
(cd "$foreign2" && "$INSTALL") > "$work/install4.log" 2>&1
cell install-keeps-foreign-post-commit "$(grep -c 'NOT installing the post-commit' "$work/install4.log"):$(sha256sum < "$foreign2/.git/hooks/post-commit")" "1:$f2sha"
# A user-managed hook and a user-set core.hooksPath are the user's: the writer changes neither.
userhp=$work/userhp
git init -q "$userhp"
mkdir -p "$userhp/.githooks"
printf '#!/bin/sh\n# a user-managed pre-commit\nexit 0\n' > "$userhp/.githooks/pre-commit"
printf '#!/bin/sh\n# a user-managed pre-commit\nexit 0\n' > "$userhp/.git/hooks/pre-commit"
chmod +x "$userhp/.githooks/pre-commit" "$userhp/.git/hooks/pre-commit"
git -C "$userhp" config core.hooksPath .githooks
ush=$(cat "$userhp/.githooks/pre-commit" "$userhp/.git/hooks/pre-commit" | sha256sum)
(cd "$userhp" && "$INSTALL") > "$work/install-userhp.log" 2>&1
cell install-keeps-user-hooksPath "$(git -C "$userhp" config --get core.hooksPath):$(cat "$userhp/.githooks/pre-commit" "$userhp/.git/hooks/pre-commit" | sha256sum)" ".githooks:$ush"

# ── the hook ──
# Every commit below runs under a private TMPDIR, which must be empty after it: a hook that `exec`s
# pre-commit loses its EXIT trap and leaks a whole export per commit.
export TMPDIR=$work/tmp
reset() { git reset -q --hard; printf 'base\n' > w.txt; }
: > "$work/target"
# 1. an unstaged tracked edit untouched throughout; a concurrent write survives; the commit lands
echo w.txt > "$work/target"
reset
echo good > c.txt
git add c.txt
echo unstaged >> u.txt
before=$(sha256sum u.txt | cut -c1-64)
git commit -qm one > "$work/1.log" 2>&1
rc=$?
cell no-write-in-window "$(cat "$work/in-window.sha")" "$before"
cell no-write-after "$(sha256sum u.txt | cut -c1-64)" "$before"
cell concurrent-write-survives "$(tail -1 w.txt)" late
cell commit-lands "$rc" 0
# 1b. a concurrent write to the UNSTAGED-EDITED file itself (the stash's conflict case) survives
reset
echo good1b > c.txt
git add c.txt
echo unstaged >> u.txt
echo u.txt > "$work/target"
git commit -qm oneb > "$work/1b.log" 2>&1
rc=$?
cell concurrent-write-to-edited-file-survives "$(tail -1 u.txt)" late
cell commit-lands-1b "$rc" 0
: > "$work/target"
# 2. a staged red refuses
reset
echo BAD > c.txt
git add c.txt
git commit -qm two > "$work/2.log" 2>&1
cell staged-red-refuses "$?" 1
# 3. a staged green passes with an unstaged red on the same file
reset
echo good2 > c.txt
git add c.txt
echo BAD >> c.txt
git commit -qm three > "$work/3.log" 2>&1
rc=$?
cell staged-green-unstaged-red-passes "$rc" 0
cell committed-content-is-staged "$(git show HEAD:c.txt)" good2
# 4. `git commit -- <path>` records the path's worktree bytes, not the index's: judged on those
reset
echo BAD > c.txt
git add c.txt
echo goodp > c.txt
git commit -qm pathspec -- c.txt > "$work/4.log" 2>&1
cell pathspec-judges-recorded-tree "$?" 0
# 5. `git commit -a` records the worktree: a BAD there refuses even with a good index
reset
echo gooda > c.txt
git add c.txt
echo BAD > c.txt
git commit -qam all > "$work/5.log" 2>&1
cell commit-a-judges-recorded-tree "$?" 1
# 6. the declared chained command runs, and its refusal refuses the commit
reset
echo goodc > c.txt
git add c.txt
touch "$work/chain-refuse"
git commit -qm chain > "$work/6.log" 2>&1
rc=$?
rm -f "$work/chain-refuse"
cell chained-command-refuses "$rc:$(grep -c CHAIN-REFUSED "$work/6.log")" 1:1
# 7. a linked worktree is gated by the common-dir slot, with nothing materialised in it
reset
git worktree add -q --detach "$work/wt" HEAD
cd "$work/wt" || exit 1
echo unstaged-wt >> u.txt
wbefore=$(sha256sum u.txt | cut -c1-64)
echo BAD > c.txt
git add c.txt
git commit -qm wt-red > "$work/7.log" 2>&1
cell worktree-staged-red-refuses "$?" 1
echo goodwt > c.txt
git add c.txt
git commit -qm wt-green > "$work/7b.log" 2>&1
rc=$?
cell worktree-staged-green-lands "$rc:$(sha256sum u.txt | cut -c1-64)" "0:$wbefore"
cd "$repo" || exit 1
# 8. the post-commit slot: every declared command runs in the real checkout, a failure does not stop
# the next one, and the commit stands
reset
: > "$work/post.log"
echo goodpost > c.txt
git add c.txt
git commit -qm post > "$work/8.log" 2>&1
rc=$?
cell post-commit-commit-stands "$rc" 0
cell post-commit-runs-in-checkout-after-a-failure "$(cat "$work/post.log")" "$repo $(git rev-parse HEAD)"
cell post-commit-names-the-failure "$(grep -c "post-commit command post-fail.sh failed (exit 3)" "$work/8.log")" 1
# 9. the pre-push slot: git's arguments and ref lines reach the command; its refusal refuses
git init -q --bare "$work/remote.git"
git remote add origin "$work/remote.git"
touch "$work/push-refuse"
git push -q origin main > "$work/9.log" 2>&1
rc=$?
rm -f "$work/push-refuse"
cell pre-push-refusal-refuses "$rc:$(grep -c PUSH-REFUSED "$work/9.log"):$(git -C "$work/remote.git" rev-parse -q --verify main || echo absent)" "1:1:absent"
git push -q origin main > "$work/9b.log" 2>&1
rc=$?
cell pre-push-pass-lands "$rc:$(git -C "$work/remote.git" rev-parse main)" "0:$(git rev-parse main)"
cell pre-push-gets-git-arguments "$(cat "$work/push.args")" "origin $work/remote.git"
cell pre-push-gets-ref-lines "$(cut -d' ' -f1 "$work/push.stdin")" "refs/heads/main"
# 10. with the slots no longer declared, the writer removes what it wrote, and only that
"$INSTALL_BARE" > "$work/install5.log" 2>&1
cell install-removes-undeclared-slots "$([ -e .git/hooks/post-commit ] && echo pc)$([ -e .git/hooks/pre-push ] && echo pp)" ""
# 11. the slots are shared and the declarations per revision; presence is judged by the revision
"$INSTALL" > "$work/install6.log" 2>&1
git worktree add -q --detach "$work/wt2" HEAD
cd "$work/wt2" || exit 1
# 11a. a commit that deletes a declared command refuses: deleting a gate is never silent
git rm -q chain.sh post.sh post-fail.sh push.sh
git commit -qm drop > "$work/11a.log" 2>&1
cell deleting-a-declared-command-refuses "$?:$(grep -c 'refused: chain.sh is declared and tracked' "$work/11a.log")" "1:1"
# 11b. a revision that does not carry them (deleted past the gate on purpose): each is skipped and
# named, never run (each refusal flag is set to prove it)
git commit -qm drop --no-verify > "$work/11b0.log" 2>&1
touch "$work/chain-refuse" "$work/push-refuse"
: > "$work/post.log"
echo goodwt2 > c.txt
git add c.txt
git commit -qm undeclared > "$work/11.log" 2>&1
rc=$?
cell absent-chained-is-skipped "$rc:$(grep -c 'skipped chain.sh: this revision does not carry it' "$work/11.log")" "0:1"
cell absent-post-commit-is-skipped "$(cat "$work/post.log"):$(grep -c 'skipped post.sh: this revision does not carry it' "$work/11.log")" ":1"
git push -q origin HEAD:refs/heads/wt2 > "$work/11b.log" 2>&1
rc=$?
cell absent-pre-push-is-skipped "$rc:$(grep -c 'skipped push.sh: this revision does not carry it' "$work/11b.log")" "0:1"
rm -f "$work/chain-refuse" "$work/push-refuse"
cd "$repo" || exit 1
# 11c. a declared command the revision tracks but the disk lacks refuses: a gate cannot fail open
reset
rm chain.sh
echo goodm > c.txt
git add c.txt
git commit -qm missing > "$work/11c.log" 2>&1
cell missing-declared-command-refuses "$?:$(grep -c 'refused: chain.sh is declared and tracked' "$work/11c.log")" "1:1"
git checkout -q HEAD -- chain.sh
# 12. the guarded writer touches only a repository holding the flake's revision (den-hoag-0f5jl)
own=$work/own
git init -q "$own"
printf 'own\n' > "$own/f"
git -C "$own" add f
GIT_AUTHOR_DATE=1970-01-01T00:00:00Z GIT_COMMITTER_DATE=1970-01-01T00:00:00Z git -C "$own" commit -qm own --no-verify
cell guard-fixture-is-the-flake-revision "$(git -C "$own" rev-parse HEAD)" "$GUARD_REV"
# 12a. a foreign repository: another consumer's gen-harness slots; entered from a subdirectory.
# Unguarded, the writer replaces and deletes them.
alien=$work/alien
mkdir -p "$alien/sub"
git -C "$alien" init -q
printf '#!/bin/sh\n# gen-harness: staged-tree commit hook (another consumer)\nexit 0\n' > "$alien/.git/hooks/pre-commit"
printf '#!/bin/sh\n# gen-harness: post-commit hook (another consumer)\n' > "$alien/.git/hooks/post-commit"
printf '#!/bin/sh\n# gen-harness: pre-push hook (another consumer)\n' > "$alien/.git/hooks/pre-push"
alien_state() { (cd "$alien/.git" && find . -path ./objects -prune -o -type f -print | sort | xargs sha256sum) | sha256sum; }
asha=$(alien_state)
nargs=$(wc -l < "$work/nix-store.args")
(cd "$alien/sub" && "$GUARD_INSTALL") > "$work/guard1.out" 2> "$work/guard1.log"
rc=$?
cell guard-foreign-repo-untouched "$rc:$(alien_state)" "0:$asha"
cell guard-foreign-roots-nothing "$(wc -l < "$work/nix-store.args")" "$nargs"
cell guard-foreign-names-both "$(wc -c < "$work/guard1.out"):$(wc -l < "$work/guard1.log"):$(grep -cF "$alien does not hold this devshell's flake revision $GUARD_REV" "$work/guard1.log")" "0:1:1"
# 12b. positive controls: the flake's own checkout, and a linked worktree of it, still install
(cd "$own" && "$GUARD_INSTALL") > "$work/guard2.log" 2>&1
cmp -s "$SLOT" "$own/.git/hooks/pre-commit" && r=same || r=differs
cell guard-own-checkout-installs "$r:$(readlink "$own/.git/gen-harness-pre-commit-worktree")" "same:$GUARD_HOOK"
git -C "$own" worktree add -q --detach "$work/own-wt" HEAD
rm -f "$own/.git/hooks/pre-commit"
(cd "$work/own-wt" && "$GUARD_INSTALL") > "$work/guard3.log" 2>&1
cmp -s "$SLOT" "$own/.git/hooks/pre-commit" && r=same || r=differs
cell guard-own-worktree-installs "$r" same
# 13. the slot is shared and the declarations per worktree: two linked worktrees whose revisions
# declare different chained commands, installed in either order, each commit running its own last
# entry's (den-hoag-hook-decl-per-revision-ccwc3). Both commands are tracked in both revisions,
# so the log, not presence, tells which ran. The fixture's commits are fixed (REV_A, REV_B).
per=$work/per
git init -q "$per"
printf '#!/bin/sh\necho a >> "$ORACLE_WORK/per.log"\n' > "$per/a.sh"
printf '#!/bin/sh\necho b >> "$ORACLE_WORK/per.log"\n' > "$per/b.sh"
printf 'f\n' > "$per/f"
chmod +x "$per/a.sh" "$per/b.sh"
pc() { git -C "$per" add -A && GIT_AUTHOR_DATE=1970-01-01T00:00:00Z GIT_COMMITTER_DATE=1970-01-01T00:00:00Z git -C "$per" commit -qm "$1" --no-verify; }
pc per-base
git -C "$per" checkout -q -b a
printf 'a\n' > "$per/ra"
pc rev-a
git -C "$per" checkout -q -b b main
printf 'b\n' > "$per/rb"
pc rev-b
git -C "$per" checkout -q main
cell per-worktree-fixture-revs "$(git -C "$per" rev-parse a b | tr '\n' ' ')" "$REV_A $REV_B "
git -C "$per" worktree add -q "$work/per-a" a
git -C "$per" worktree add -q "$work/per-b" b
percommit() { : > "$work/per.log"; (cd "$work/per-$1" && echo "$2" >> f && git add f && git commit -qm "$2") > "$work/13-$1-$2.log" 2>&1; echo "$?:$(tr -d '\n' < "$work/per.log")"; }
(cd "$work/per-a" && "$INSTALL_A") > "$work/13i1.log" 2>&1
(cd "$work/per-b" && "$INSTALL_B") > "$work/13i2.log" 2>&1
cell per-worktree-a-then-b "$(percommit a one) $(percommit b one)" "0:a 0:b"
(cd "$work/per-b" && "$INSTALL_B") > "$work/13i3.log" 2>&1
(cd "$work/per-a" && "$INSTALL_A") > "$work/13i4.log" 2>&1
cell per-worktree-b-then-a "$(percommit a two) $(percommit b two)" "0:a 0:b"
cell per-worktree-slot-holds-no-list "$(grep -cE '(a|b)\.sh' "$per/.git/hooks/pre-commit")" 0
# 13b. two worktrees at ONE sha, one entered with an uncommitted declaration (b): the clean one
# still runs its own entry (a). A hook keyed by HEAD's sha would hand it the dirty one's.
git -C "$per" worktree add -q --detach "$work/per-s1" "$REV_A"
git -C "$per" worktree add -q --detach "$work/per-s2" "$REV_A"
(cd "$work/per-s1" && "$INSTALL_A") > "$work/13b1.log" 2>&1
(cd "$work/per-s2" && "$INSTALL_A_DIRTY_B") > "$work/13b2.log" 2>&1
cell same-sha-dirty-entry-stays-its-own "$(percommit s1 one) $(percommit s2 one)" "0:a 0:b"
# 13c. a third writer elsewhere (another revision, declaring a) enters last: neither worktree at the
# shared sha changes what it runs.
(cd "$work/per-b" && "$INSTALL_B_DECLARES_A") > "$work/13c.log" 2>&1
cell third-writer-changes-neither "$(percommit s1 two) $(percommit s2 two)" "0:a 0:b"
# 13d. two worktrees at ONE sha, BOTH entered dirty with different declarations, in either order:
# neither can affect the other.
git -C "$per" worktree add -q --detach "$work/per-d1" "$REV_A"
git -C "$per" worktree add -q --detach "$work/per-d2" "$REV_A"
(cd "$work/per-d1" && "$INSTALL_A_DIRTY_B") > "$work/13d1.log" 2>&1
(cd "$work/per-d2" && "$INSTALL_A_DIRTY_AB") > "$work/13d2.log" 2>&1
cell two-dirty-same-sha-d1-then-d2 "$(percommit d1 one) $(percommit d2 one)" "0:b 0:ab"
(cd "$work/per-d2" && "$INSTALL_A_DIRTY_AB") > "$work/13d3.log" 2>&1
(cd "$work/per-d1" && "$INSTALL_A_DIRTY_B") > "$work/13d4.log" 2>&1
cell two-dirty-same-sha-d2-then-d1 "$(percommit d1 two) $(percommit d2 two)" "0:b 0:ab"
# 13e. a normal CLEAN entry in the MAIN checkout, whose git dir is the common dir: it runs its own
# entry even after a linked worktree enters later and rewrites the common-dir hook.
(cd "$per" && "$INSTALL_BASE_A") > "$work/13e1.log" 2>&1
(cd "$work/per-b" && "$INSTALL_B") > "$work/13e2.log" 2>&1
: > "$work/per.log"
(cd "$per" && echo clean >> f && git add f && git commit -qm clean) > "$work/13e3.log" 2>&1
cell clean-entry-main-checkout-runs-its-own "$?:$(tr -d '\n' < "$work/per.log") $(percommit b clean)" "0:a 0:b"
# 14. compatibility: a slot an OLDER writer wrote (the whole hook, its list baked in) still gates a
# commit, and this writer recognises and replaces it; the slot keeps the marker an older writer
# looks for before it replaces a slot.
tmp=$(mktemp "$per/.git/hooks/.pre-commit.XXXXXX")
cat "$HOOK_A" > "$tmp"
chmod +x "$tmp"
mv -f "$tmp" "$per/.git/hooks/pre-commit"
r=$(percommit b three)
(cd "$work/per-b" && "$INSTALL_B") > "$work/14.log" 2>&1
cmp -s "$SLOT" "$per/.git/hooks/pre-commit" && r="$r:same" || r="$r:differs"
cell older-writer-slot-compatible "$r:$(grep -cF '# gen-harness: staged-tree commit hook' "$SLOT")" "0:a:same:1"
cell no-export-leaked "$(find "$TMPDIR" -mindepth 1 -maxdepth 1 | wc -l)" 0
if [ "$fail" != 0 ]; then
  for f in "$work"/*.log; do echo "── $f"; cat "$f"; done
fi
exit $fail

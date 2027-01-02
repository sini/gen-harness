# gen-harness

The CI harness the gen ecosystem's test flakes are built from: `mkCi` and the flake module it
imports. A library's `ci/flake.nix` calls it and gets nix-unit wiring, treefmt with the tree-root
invariant, a devshell, pre-commit hooks and the `flake.tests` and `flake.testsError` options.

**It declares no gen library input, and that is the whole point of it being a repository.**

## Why it is separate

Every gen library's `ci/flake.nix` needs the harness. While the harness lived in the `gen` hub,
reaching it meant pinning the aggregator — and the aggregator pins twenty libraries, including the
one whose suite is asking. A library's test harness depended on the aggregator that depended on the
library, and each consumer's ci lock inherited the whole fan: on the order of ninety gen nodes,
across twenty libraries, at twenty excess revisions, to reach a two-file harness.

The harness needed one function from all of that. So it carries the function and drops the
dependency: the cycle is gone by construction rather than managed, and a consumer's ci lock holds
the harness plus the tools, with no library it did not ask for.

## Using it

```nix
{
  inputs = {
    gen-harness.url = "github:sini/gen-harness";
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.xz";
  };

  outputs =
    inputs@{ gen-harness, ... }:
    gen-harness.lib.mkCi {
      inherit inputs;
      name = "gen-schema";
      testModules = ./tests;
      specialArgs = { genSchema = import ../lib; };
    };
}
```

`lib.mkCi` is the only output. Its arguments:

| argument       | meaning                                                                       |
| -------------- | ----------------------------------------------------------------------------- |
| `inputs`       | the calling flake's inputs — `nixpkgs` is required, tools are optional        |
| `name`         | the library's name; labels the generated checks, devshell and hook binaries   |
| `testModules`  | a directory of test modules, imported as a tree                               |
| `readRoots`    | paths the suite reads BESIDES `testModules`; added to it, never replacing it  |
| `specialArgs`  | extra module arguments; overrides anything the harness sets, `genPrelude` too |
| `extraModules` | flake-parts modules appended to the harness's own                             |

A test module sets `flake.tests.<suite>.<name> = { expr; expected; };` and receives `name`,
`genInputs`, `genPrelude` and whatever `specialArgs` adds. Run the suites with
`nix develop ./ci --command ci`. Bare `ci` guards the read domain, reads back the `nix` binary on PATH (`readbackEvaluator` — failing on a wrong family or unreadable `nix`, and printing a plain-words note without failing on a same-family version difference), and runs `nix-unit --flake ./ci#tests`. That readback proves which `nix` runs the CLI and `checks.*`, **not** the evaluator `nix-unit` is linked with (`nix-expr` 2.35.6 at the current pin, whatever stands on PATH), which produces the printed `N/N successful` count.

A test leaf may carry an optional open `meta` record (e.g. `{ description; tags; capability; notes; refs; platforms; }`), exposed lazily alongside repo-relative source positions as `flake.testInventory` (`ci --inventory`). Targeted `ci <suite>` runs both `tests` and `testsError` sequentially if the suite has cells on both planes; `ci <suite.test>` auto-selects its plane when unique and refuses ambiguous or missing targets (`rc=1`). Explicit `ci --tests-error [<target>]` runs the locked evaluator's process reader, and `ci --tests-error-type [<target>]` checks `expectedError.type` via `nix-unit`. Discover tagged tests via `jq`, then run directly:

```sh
nix eval --json ./ci#testInventory | jq -r '.tests | to_entries[] | .key as $s | .value | to_entries[] | select((.value.meta.tags // []) | index("deadbug")) | "\($s).\(.key)"'
```

Bare `ci` then builds every declared check except `tests-error`, one per `nix build` so each failure
is named. **The per-evaluator value gate is `checks.default`.** The `nix` on PATH evaluates the
assertions over `flake.tests` when evaluating that check and gives a pass or fail without a count.
`ci --tests-error` runs the error plane and builds `checks.tests-error`. Where declared,
`ci --tests-process` runs the process plane. Both planes use the locked evaluator for the
devshell's family.

A consumer that owes no `AGENTS.md` capability sheet declares it
through `extraModules` as `{ gen.ci.agentsMd.sheet = "not-owed"; }`; the `agents-md-citations`
check then holds the tree to that declaration and refuses a sheet present beside it, while a
consumer that declares nothing owes a sheet and is refused without one. A consumer whose root
`AGENTS.md` is agent instructions rather than a capability sheet declares
`{ gen.ci.agentsMd.sheet = "instructions"; }`: the file must be present and non-empty, and no
citation region is read from it. An owed sheet is checked only inside its declared region, the
lines between `<!-- gen-citations:begin -->` and `<!-- gen-citations:end -->`, which must be a whole
section. A citation outside that region is not checked, so it can go stale with the check still
green. The scope is deliberate: over a whole sheet, sentences that truthfully name absent things
(a deleted probe, a former spelling) look exactly like stale citations, and reading the whole
sheet was measured at 43-57% false reds.

`checks.root-surface` holds a repository's root `default.nix` the same way. By default it is owed:
the root is applied at its own declared point (`import <root> { }`, or the root itself when it is a
set) and every published name, a path through plain namespaces with `_type`-tagged values,
derivations and functions as leaves, must evaluate. A repository with no root entry declares
`{ gen.ci.rootSurface.entry = "not-owed"; }`. A
re-exported foreign namespace is not the library's published surface: it is declared with its
origin, `gen.ci.rootSurface.foreign."<name-path>" = "<origin>";`, the walk stops there, and a
declaration the walk never stops at is refused by name. The green is a statement about the library at its own
declared point only (`root-surface.nix` states the scope), and the walk has no depth bound: a
cyclic namespace reds with `max-call-depth exceeded`.

`checks.ci-plane-coverage` holds a repository's CI to gen-harness's three-evaluator
`evaluators.yml` the same way. By default it is owed: a repository with `.github/workflows` has a
job calling it at the locked harness rev. A repository whose CI is not an evaluator matrix declares
`{ gen.ci.evaluators = "not-owed"; }`; the check then requires at least one workflow, refuses any
workflow that calls `evaluators.yml` at any ref, and refuses a declared error plane, whose purpose
is to run under every evaluator.

`checks.readme-test-counts` holds a README's test counts to the suites, and only where the README
asks for it. A line of the root `README.md` carrying `<!-- gen:tests -->` states figures this
check reads, and each must equal what this ci evaluates to. Two forms are read on a marked line, and
nothing else is:

- `<N> tests across <M> suites` states that `./ci#tests` collects N cells in M suites;
- `./ci#tests` or `./ci#testsError`, then `⇒`, then `<A>/<B>` states that the named plane collects
  A cells and B cells. Spaces and backticks around the arrow are allowed, so
  `` (`nix-unit --flake ./ci#tests` ⇒ `310/310 successful`) `` is one such claim.

```markdown
**310 tests across 17 suites** (`nix-unit --flake ./ci#tests` ⇒ `310/310 successful`). <!-- gen:tests -->
```

A cell is a `test`-prefixed attribute, counted as nix-unit counts it, and a suite is a top-level
attribute of the plane. The count reads names only: no test is re-run. The phrase form always reads
`./ci#tests`; an error-plane figure is written in the ratio form. A marked line carries only claims
this check reads: once the claims are read, any digit left on it refuses the line, whether it is
another figure (`**310** tests`, `35 suites, 476 tests`, `1,234 tests`) or a sha or a date, so such
text goes on an unmarked line. A marked line that states neither form is refused too, and so is a claim on a plane that collects no cells, which is
how a `./ci#testsError` claim reads in a repository with no error plane. The harness's own
`gen-ci-examples` suite is counted like any other, so a harness change to it moves a marked caller's
figures at that caller's relock.

Put the marker on the line that carries the figures, but not at its start: a line opening with
`<!--` is an HTML block in CommonMark, and the rest of it renders raw. A marker inside a code span
or a fenced block is shown, not applied, so a README can quote it; spans and fences are paired as
CommonMark pairs them. A marker in an indented code block or a multi-line HTML comment is applied,
and the quoted line is judged. A README without the marker gets no such check, so writing the marker
is the whole opt-in.

`examples/` is held the same way. Each directory under it is declared with the value the suite
should force, `gen.ci.examples.<dir> = <value>;`, usually the example's `outputs` applied to the
suite's own library values, so the example runs on the working tree and never on its own lock:

```nix
gen.ci.examples.demo = (import ../../examples/demo/flake.nix).outputs {
  gen-algebra.lib = genAlgebra;
  nixpkgs.lib = lib;
};
```

The generated suite `tests.gen-ci-examples` holds three things: the declared names equal the
directories on disk (so an undeclared example reds), each value forces under `deepSeq`, and every
nix-unit leaf inside it holds (`expected` equal, `expectedError` throwing; the error's message is
not checked). An example that cannot be evaluated from the member's own suite without reaching a
published copy of the member is excluded by name instead, citing the row that tracks it:

```nix
gen.ci.examplesExcluded.demo = {
  row = "issue-42";
  reason = "its flake takes the hub, which pins this repository";
};
```

The totality cell counts it, the force and leaves cells skip it, and it gets one cell of its own,
`test-demo-excluded-citing-issue-42`, so every run lists it with its row. That cell reds on a
blank `row` or `reason`, on a directory that is not on disk, and on a name also declared in
`gen.ci.examples`.

An **integration example** reaches the member through another flake (the gen hub, or a sibling
whose inputs pin the member), so it cannot be given the member's values directly. Its lock is not
committed, and it is declared through the module argument `exampleAtOwnLock`, with the directory and
a function from the example's flake to the value to force:

```nix
{ exampleAtOwnLock, ... }:
{
  gen.ci.examples.demo = exampleAtOwnLock "demo" (flake: { inherit (flake) docs fleet; });
}
```

The root `.gitignore` carries one anchored line per integration example, never a glob, since a
library example beside it keeps its committed lock:

```
/examples/demo/flake.lock
```

To move an example into this class, add the line and delete the lock with `git rm examples/demo/flake.lock`, not `git rm --cached`: a lock left on disk is ignored, and `ci` refuses
git-unknown bytes under `examples/`, ignored ones included. Running the example's own README
commands writes that lock again (`nix eval .#fleet` in `examples/demo` locks it), and `ci` refuses
until it is deleted.

The suite holds the class in one cell, `test-demo-integration-lock-is-not-committed`. It reds on a
committed lock, on a `.gitignore` without the exact line (without it `relock` does not classify the
example, and nothing would force it), and on a declaration naming another directory. The value is
forced by `relock`, not by this suite: the git-filtered source holds no lock to evaluate. Each
`relock` locks the example fresh in a scratch copy and forces the value over the example's flake,
evaluated at that lock with every node that is this repository (any depth, matched as the
`ci-self-input` scanner matches) replaced by the working tree, built from the tree's own root
lock. The cells are the flake output `examplesAtRelock`, and `relock` reads nothing else.

The option defaults to `{ }`, so every consumer is held: a directory under `examples/` that is
neither declared nor excluded reds the totality cell, and no value switches the suite off. A
consumer with no `examples/` directory, nothing declared and nothing excluded gets no suite.

The scanner's match is published as one rule, `lock-node.nix`: which repository a lock node's `locked`
attributes name, `locked.repo`, else a `git` node's last `locked.url` segment without `.git`, else
`null`. A test module takes it as the module argument `lockedRepo` (`locked -> string | null`), and
a reader outside `mkCi`, such as the hub's ci, takes `gen-harness.lib.lockedRepo`. The scanner and
`relock` read the same rule as a jq `def`.

### The declared read domain

A suite's evaluator reads a **git-filtered** copy of the repository, so a file git does not know
about — untracked, or gitignored — is absent from the source the cells are collected from and
evaluated against. The suite then reports a number that agrees with itself while being short: add
`ci/tests/new-guard.nix` carrying the cell that proves your new guard fires, forget to `git add`
it, and the run is **byte-identical** to the run without it.

So the three invocation points **the harness itself wires** — the `ci` and `ci-error` pre-commit
hooks and the `ci` devshell command — refuse before `nix-unit` is reached if anything under the
declared roots is git-unknown, or is a tracked symlink or submodule whose target the declaration
does not also cover. It does **not** refuse on tracked-modified, tracked-deleted or staged files:
those are fully visible to the evaluator with their worktree bytes, and refusing them would reject
every commit touching a test cell. A hand-typed `nix-unit --flake ./ci#tests` is not guarded, and
neither is `nix flake check ./ci`: both read the git-filtered copy and report green over the cell
they cannot see. So `nix develop ./ci --command ci` is the command to run the suites and checks by.

The staged commit hook builds `checks.<system>.agents-md-citations` under the same memory cap
whenever a staged path ends in `.md` or `.nix`, including deletions and either side of a rename.
It checks the full staged tree so an unstaged correction cannot hide a stale citation.
A Markdown-only change runs this check and formatting. Only staged Nix files trigger the suites.

The `ci` and `ci-error` hooks also run `nix-unit` under a memory cap (`memory-cap.nix`): on Linux,
when the calling process is already inside a verified unified cgroup v2 ancestor whose effective
`memory.max` and `memory.swap.max` are finite and at or below the cap (`12G` and `2G` by default),
the payload runs in place without opening a sibling scope; otherwise it runs in a standalone
`systemd-run --user --scope` (`MemoryMax=12G`, `MemorySwapMax=2G`, `--expand-environment=no`) with
an in-scope cgroup v2 containment check before exec'ing the payload, passing the exit status through
and naming a 137. Where containment cannot be verified on Linux the wrapper fails closed (exit 125)
naming the cause; on Darwin it keeps the owner-ruled silent exec omission.

The refusal covers every git-unknown byte under a root, whatever its extension or name — a file the
collector would skip, `_`-prefixed or not `.nix`, refuses too, because the root is also a read
domain. The remedy is always the same: `git add` the file, or move it out from under the root.

Those three are the harness's own, and they are not the whole set: a consumer's `extraModules` may
wire further invocation points — a runner of its own over some other output, say — and those run
the guard only if they call it themselves. That is why the count is stated as the harness's rather
than as the repository's: nothing here can enumerate what a consumer adds.

The guard itself is `lib.readRootsGuard { pkgs, name, sourceRoot, roots, publicationRoots ? [ ] }`, published for a
non-mkCi consumer to run the SAME check `mkCi` wires — the gen hub, whose gate exposes flake checks
rather than a nix-unit `tests` output and so cannot take the module. `flakeModule.nix` imports the
same file for the three invocation points above, so an `mkCi` consumer's guard and the hub's are
one value, never two statements of one check. `publicationRoots` is a second, per-root mode for the hub: it refuses untracked files the repository does not ignore (the next `git add -A` would publish them), where `roots` refuse every git-unknown byte, ignored ones included.

`testModules` is covered unconditionally, so **most suites declare nothing**. A suite that reads
outside its collection root — a corpus of documents, a fixture tree beside `ci/` — lists those
paths in `readRoots`, and they are **added** to the collection root rather than replacing it.
`examples/` is added by the harness whenever the repository carries it, with the same semantics as
every other root: a gitignored file under it, such as a `result` link left by `nix build` inside an
example, is refused too.

### Tools

The harness declares eight inputs — `nixpkgs` and the seven tools `mkCi` and its flake module
resolve: `nix-unit`, `treefmt-nix`, `devshell`, `flake-root`, `git-hooks-nix`, `import-tree`,
`flake-parts`. A consumer that declares one of these by the same name gets its own; otherwise the
harness's declaration is used. Five of the seven are declared by no consumer in the ecosystem
today, so they are not optional extras — a harness missing one does not degrade, it fails to
evaluate.

### `relock`

The devshell's `relock` bumps the repository's locks, root first and then `./ci`: bare `relock`
moves every declared input to its own tip, and `relock <input>...` moves each one named. Every name
is checked before any input moves, so one undeclared name refuses the whole call by name and writes
nothing. An input that `follows` another is refused the same way, because it moves only with what it
follows. Each `examples/<d>/flake.lock`
is bumped after both, unless git ignores it (an integration example, below) or it resolves to this
repository: that one is skipped and named, and a bump that would make it resolve here is restored
and named.

Last, on every run that is not refused, `relock` runs the **integration step**. Each example whose
`examples/<d>/flake.lock` git ignores is locked fresh in a scratch copy of the tracked tree (with
working-tree contents), and the cells of `ci#examplesAtRelock` are evaluated there, one by one,
from a `path:` source and with no `--impure`. The working tree is never written. Its output is a
contract, and den-ag-design's `relock-all` matches on it:

| outcome                 | output                                                                                                                                                            | exit |
| ----------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---- |
| every cell holds        | `examples/<d>: integration example, locked fresh, N cells hold over the working tree` on stdout                                                                   | 0    |
| a cell does not hold    | `examples/<d>: <cell> does not hold` and its error on stderr, then a line opening `INTEGRATION-RED:` on stderr                                                    | 4    |
| the step cannot measure | `CONTROL FAILED` on stderr: an example that cannot be locked, unreadable cells, an ignored set that differs from the declared one, or a working tree that changed | 2    |

Exit 4 is the step's own code. The locks are written and kept, and the tooling has followed: a 3
(the hook or the formatter failed) exits before the step runs. Outside a git worktree the step
cannot classify anything and prints that it did not run. `relock --help`
has the rest.

### The three-evaluator workflow

The gen libraries must work under upstream Nix, Determinate Nix and Lix (owner ruling,
2026-09-24), and the CI that holds them to it lives here, as one reusable workflow:

```yaml
name: CI
on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
  workflow_dispatch:
jobs:
  evaluators:
    uses: sini/gen-harness/.github/workflows/evaluators.yml@<the gen-harness rev in ci/flake.lock>
```

Each of the three columns installs its own evaluator at a pinned version and runs the caller's
`nix flake check` lines, evaluates the ci devShell (Determinate's `flake check` does not force it),
and evaluates `checks.default` in the caller's test flake with that column's evaluator.
For a repository that declares an error plane, the flake check also runs `checks.tests-error`:
it builds the column's own evaluator release from the harness's engine input and evaluates every
`testsError` cell with it in the build sandbox, one process per cell, because nix-unit is linked
against one upstream nix-expr whatever evaluator is installed. The column's `evaluator identity`
step refuses a run whose `nix` is not that engine's store path. The check evaluates `ci/flake.lock`
as written, so an in-memory `--override-input` of a ci input is refused by name: write the lock to
test a harness change against a consumer. The build copies each input tree it reaches into its own
build directory once and points the lock at the copies, so a cell re-reads a local copy rather than
the store (Determinate re-hashes every `path` input in each process), and it refuses by name a lock
node still read from the store. On Determinate, which reads an input in place, an error message that
prints an input location therefore reads the build directory; Nix and Lix print their private-store
copy either way. Move the caller's `evaluators.yml@<sha>` to the same rev
in that act, as `relock` does: `checks.ci-plane-coverage` refuses a workflow ref that differs from the
locked harness (`caller-ref-is-locked-harness`), and bare `ci` builds that check. A caller outside the declarer's flake builds the same
check through `lib.checks.errorPlane`, and its `rebind` judges the plane with named root inputs
grafted onto another lock's pins; the refusal then reads the grafted lock. The `nix` column also
keeps the nix-unit step, which alone checks `expectedError.type`. Where
`ci/tests-process.nix` exists, the process plane runs through `ci --tests-process`: the consumer's
`apps.<system>.tests-process` program, run outside the sandbox so its cells call the column's
`nix-instantiate`, and refused if its closure carries an evaluator (`process-plane.nix`). The program
and `ci --tests-error`'s runner run on the ci lock's engine of the family evaluating the devshell
(`lockEvaluator`): where PATH's `nix` and `nix-instantiate` are already that engine with the settings
`evaluator identity` reads, as in a column, nothing changes and the run prints
`lock evaluator: <family> <engine> (found on PATH)`; anywhere else, a host's own Nix included, the
engine is realised under `ci/.gcroots/evaluator-<family>`, put first on PATH with its `nix.conf`
appended to `NIX_CONFIG` and `NIX_PATH` unset, and the line says `pinned`. A local run then matches the
column on the keys the identity step reads; the host's other settings stay in force. To run another
family's engine, enter the devshell with that family's `nix`. Formatting runs once.

A green column does not cover a check that evaluates inside its build sandbox through `pkgs.nix`:
that evaluation is the same in all three columns.

A column's `eval-cores` stays as its installer wrote it, so Determinate's correctness cells run under
its parallel evaluator. A thunk count is defined only for a serial run, so every evaluation whose
`NIX_SHOW_STATS` counters are read carries `lib.serialEval`'s options as argv: `{ pkgs }` gives a
bash library whose `serialEvalOptions <nix-instantiate path>` sets the array `SERIAL_EVAL`, once per
runner, to `--option eval-cores 1` where the evaluator has that setting and to nothing where it does
not, exiting 2 when it cannot tell. The devshell exports the library as `GEN_SERIAL_EVAL` for scripts
run outside a flake app.

For a local three-evaluator phase, explicitly build the caller's `ci#evaluators` package. It is
also available to non-`mkCi` callers through `gen-harness.lib.checks.evaluators { pkgs; system; }`,
with the harness's own evaluator inputs bound by that published builder. The aggregate has exactly
`nix`, `determinate` and `lix` directories, each with `bin/nix` and `nix.conf`, constructed from the
same engine binding and workflow configuration as the error plane. It adds no commands to PATH.
The module publishes it under `legacyPackages.<system>.evaluators`, so the reusable workflow's
ordinary `nix flake check` does not force it; explicit `ci#evaluators` still resolves to the aggregate.
The devshell's `GEN_EVALUATORS` is the caller-local installable, not a built package, so ordinary
shell entry and one-column CI do not build the other engines.

Choose a persistent phase directory and retain its registered out-link until every measuring
process has exited. Under the host's memory cap and shared heavy-run lock where required:

```sh
nix build "$GEN_EVALUATORS" --out-link "$phase/evaluators"
```

Resolve each family's executable through that root, compare its canonical target with the package
selected by the caller's written ci lock, and record its version before measuring. Invoke the absolute
path with `NIX_CONFIG` set to the contents of its own `nix.conf`, with `NIX_PATH` unset, and read
back the effective settings. Determinate's normal contract includes `lazy-trees = true`.
Keep the root's closure and GC-root relationship with the measurement evidence; a lock file or
`--no-link` build alone does not retain evaluator outputs. Counter measurements additionally source
`GEN_SERIAL_EVAL` as described above. Release the out-link only when the phase is finished.

The sha is the harness the caller's `ci/flake.lock` holds, never `@main`: the workflow calls
devshell commands from the locked harness, and a mismatch would put two versions of the harness in
one run. `relock` rewrites the sha on every run it does not refuse, and `checks.ci-plane-coverage`
refuses a skewed one. This repository calls the workflow locally.

`workflow_dispatch` is on the caller so that a negative test needs no pull request: push the planted
failure to a scratch branch, run `gh workflow run ci.yml --ref <branch>`, read that run, and delete
the branch. GitHub accepts the dispatch only if the default branch's `ci.yml` declares the trigger,
so it goes in every caller on `main`. The reusable workflow stays `workflow_call` only.

The pins are owed each evaluator's latest release. `./evaluator-pins.sh` compares them with the
upstream, Determinate and Lix release feeds and reports FRESHNESS: CURRENT, STALE (naming both
versions) or UNKNOWN when a feed cannot be read. This repository's CI shows that status as an
annotation and in the job summary, and it never reds the run, because an upstream release changes it
on unchanged inputs. A STALE pin is owed a bump through a relock. ACCEPTANCE is separate and gates:
each column's `evaluator identity` step holds the running binary to its pin, and
`ci/tests/engine-pins.nix` holds each pin to its engine input. The freshness reader is a workflow
job, not a flake check, because reading the latest release needs the network.

## The `genPrelude` surface, and the conformance rule

Every suite receives `genPrelude`, and it carries **one attribute: `hasInfix`** — the
backtracking-free substring test purity scans need, because nixpkgs `lib.hasInfix` builds a
`.*needle.*` regex whose recursion depth grows with the subject and overflows the C stack on
whole-file source reads.

It is a vendored copy of gen-prelude's, not a pin. Pinning a library here would put that library in
every consumer's lock, and every consumer whose own root pins it too would then hold two builds of
one library in a single evaluation. `ci/`'s agreement suite holds the copy to nixpkgs `lib.hasInfix`,
the reference it is a drop-in for, and gen-prelude's fidelity suite holds the original to the same
reference on the same case classes, so the duplication is instrumented rather than trusted:
copy = original is the composition of the two. That reference is two pins, this `ci/`'s nixpkgs and
gen-prelude's ci's. Nothing holds them equal; they agree while `escapeRegex` and `hasInfix` are the
same in both, and a nixpkgs change to either between the two pins opens a window until the next
relock moves both. `ci/` does not pin gen-prelude to compare directly: see the next section.

> **Conformance rule.** Any library whose ci tests consume a `genPrelude` attribute other than
> `hasInfix` — directly or through an alias — must supply `genPrelude` in its own ci `specialArgs`,
> from its self-reference's `inputs.gen-prelude.lib` — `gen-schema.inputs.gen-prelude.lib` for the
> example above.

The rule is a class, not a patch list: a suite reaching past `hasInfix` is asking for the prelude
library, and the prelude library is one flake input away at its own root. Widening this repository
to meet such a suite would make the harness a library again, and reintroduce exactly the edge it
exists to cut. A library taking this route needs `gen-prelude` declared at its **root** flake.

## Testing the harness

`ci/` is a separate flake. It hosts the harness's own suites and nothing else: it declares **no gen
input**, held by `ci/tests/no-gen-inputs.nix`. Every member's ci pins this repository, so a gen
library on this test plane is a REVISION CYCLE — relocking it moves the harness, which stales every
member's pin of it, and no relock order reaches a fixed point.

That is one instance of where a cross-library oracle may live. An oracle over subjects `S` hosted at
`h` adds an edge from `h` to each member of `S ∖ {h}`, so it is **admissible at `h` only if no
member of `S ∖ {h}` reaches `h`** — the edges would otherwise close a cycle, against ADR-0037's *"there
are no cycles"*. Every member reaches the harness, so the harness hosts no oracle with a gen subject.
Among admissible hosts, the one that already reaches every member of `S ∖ {h}` adds no edge; that
choice is a **cost preference**, not a consequence of acyclicity. The gen-dispatch × gen-select
pairing (`dispatch-select-adapter`) is therefore gen-dispatch's: its ci already pins gen-select.

It reaches `mkCi` by applying `../flake.nix`'s own `outputs` to its ci inputs, never through a
`path:..` input, which Lix refuses: the harness tests itself with itself. The
consequence is stated rather than hidden — a change that stops `mkCi` evaluating takes its own
suite down instead of reporting a red test. Indirect coverage is what catches that case today:
every library in the ecosystem builds its suite from this repository.

Cells whose `expr` **can abort** cannot live in `flake.tests`: the batch asserter behind
`checks.default` forces every `expr` it finds there, so an aborting one crashes the gate rather than
failing a cell. They go on a second output, `flake.testsError` — populated here from
`ci/tests-error.nix`, reached through `extraModules` — and run by the `ci-error` hook, which the
harness wires beside `ci` off the same guard. That holds whether they assert the abort itself
(`expectedError`) or the answer that holds only while it does not happen.

```
nix develop ./ci -c ci               # the suites, then every declared check but tests-error, guarded
nix develop ./ci -c ci --tests-error # the cells whose expr can abort, on the ci lock's engine, then checks.tests-error, guarded
nix develop ./ci -c ci --tests-process # per-process cells (apps.<system>.tests-process), on the ci lock's engine
nix flake check                      # in ci/ — treefmt, tree-root oracle, hooks; unguarded
nix-unit --flake ./ci#tests          # the suites, unguarded
nix-unit --flake ./ci#testsError     # the abort-capable cells, unguarded
```

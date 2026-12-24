# Oracle for a README's TEST-COUNT CLAIMS: a line marked `<!-- gen:tests -->` states the figures
# its own `./ci#tests` (and `./ci#testsError`) evaluate to.
#
# WHY. A README's "N tests across M suites" is a measurement pinned at the revision it was written
# at, and nothing re-reads it when a suite gains a cell. Four of twelve library READMEs had drifted
# when they were last read by hand. The figures are already in the evaluation this ci performs, so
# the claim is held to them instead of to the next reader's patience.
#
# OPT-IN BY THE MARKER, and that is the whole switch: a README without one gets no
# `checks.readme-test-counts` at all (`flakeModule.nix`, the conditional import beside
# `checks.tests-error`), so a library that has not written the marker is unaffected. A marked line
# that states nothing this check reads is REFUSED rather than passed, since a marker over prose the
# grammar does not reach would be a green with no subject.
#
# THE GRAMMAR, two claim forms read on each marked line and nothing else:
#   · `<N> tests across <M> suites` (singular `test`, `suite` too) states that `./ci#tests` collects
#     N cells in M suites.
#   · `./ci#tests` or `./ci#testsError`, then `⇒`, then `<A>/<B>`, with spaces and backticks allowed
#     around the arrow, states that the named plane collects A cells and B cells — nix-unit's
#     `passed/total`, both halves held. `` `nix-unit --flake ./ci#tests` ⇒ `310/310 successful` ``
#     reads as one such claim.
# A marked line carries ONLY claims this check reads: once the spans the two forms read are removed,
# any digit left on it refuses the line. So a bold split (`**310** tests`), another arrow, another
# command, another word order, a sha or a date cannot sit unread beside a read claim; move such a
# figure to an unmarked line. Digits with separators (`1,234`) are refused the same way, never read
# as their tail. What stays unread is a count in words and a figure on another line. Put the marker on the line
# that carries the figures, anywhere but at its very start — a line opening with `<!--` starts a
# CommonMark HTML block and renders the rest of the line raw. A marker inside code is shown, not
# applied: inside a fenced block (closed only by a run of its own character at least as long as its
# opener) or inside a code span (backtick runs paired by equal length, within the line), the line is
# prose. Two code regions are NOT recognised, and a marker in them is applied: an indented code
# block, and a multi-line HTML comment. The quoted line is then judged, so the error is a red, never
# a silent skip.
#
# THE COUNT IS NIX-UNIT'S, from `ci-plane-coverage.nix`'s `leafCount` (handed in, one statement of
# the rule): `test`-prefixed attributes, recursively, without forcing a cell body. A suite is a
# top-level attribute of the plane. So the cell counts what `nix-unit --flake ./ci#tests` reports and
# re-runs no test. A cell named without the `test` prefix is asserted by `checks.default` and
# invisible to nix-unit; it is not counted here either.
#
# ★ A CLAIM ON A PLANE THAT COLLECTS 0 CELLS IS REFUSED, `0/0` included: that is nix-unit's false
# pass, and a README stating it would hold this check to it. It is also how a claim on
# `./ci#testsError` reads in a repository that declares no error plane.
#
# ARMING. The judge is run every time over synthetic counts and seeded lines, disjoint from the live
# README: a right claim must pass, each perturbed figure and a claimless marked line must fail, and
# each arm must read exactly the claims its seed writes. An arm that stops firing reds the check, so a
# parser that no longer matches cannot read as a pass.
{ lib }:
let
  marker = "<!-- gen:tests -->";
  inherit (import ./prelude.nix) hasInfix;

  # A line with its inline code spans removed. As CommonMark pairs them: a run of n backticks opens a
  # span only if a later run of exactly n closes it, and everything between is code; a run with no
  # partner is literal. Spans are paired within the line, which is where a marker has to sit.
  outsideCode =
    s:
    let
      pieces = map (
        p: if builtins.isList p then { run = builtins.stringLength (builtins.head p); } else { text = p; }
      ) (builtins.split "(`+)" s);
      n = builtins.length pieces;
      closer =
        i: len:
        lib.findFirst (j: (builtins.elemAt pieces j).run or 0 == len) null (lib.range (i + 1) (n - 1));
      go =
        i:
        if i >= n then
          ""
        else
          let
            p = builtins.elemAt pieces i;
            j = closer i p.run;
          in
          if p ? text then
            p.text + go (i + 1)
          else if j == null then
            go (i + 1)
          else
            go (j + 1);
    in
    go 0;

  # A fence opener: up to three spaces, then three or more of one fence character, then the info
  # string, which for a backtick fence may hold no backtick. It closes only on a run of the SAME
  # character at least as long, with nothing after it but whitespace.
  fenceOpen =
    t:
    let
      m = builtins.match "[ ]{0,3}(`{3,}|~{3,})(.*)" t;
      run = builtins.head m;
      ch = builtins.substring 0 1 run;
    in
    if m == null || (ch == "`" && hasInfix "`" (builtins.elemAt m 1)) then
      null
    else
      {
        inherit ch;
        len = builtins.stringLength run;
      };
  fenceCloses =
    f: t:
    let
      m = builtins.match "[ ]{0,3}(`{3,}|~{3,})[ \t\r]*" t;
      run = builtins.head m;
    in
    m != null && builtins.substring 0 1 run == f.ch && builtins.stringLength run >= f.len;

  # (1-based line number, text) of every line carrying the marker OUTSIDE CODE. A marker inside a
  # code span or a fenced block is shown, not applied — it renders as text, and a README documenting
  # the marker (this repository's own) must not arm the check by quoting it.
  markedLines =
    text:
    let
      lines = builtins.filter builtins.isString (builtins.split "\n" text);
      step =
        acc: t:
        let
          n = acc.n + 1;
          opened = fenceOpen t;
        in
        if acc.fence != null then
          acc
          // {
            inherit n;
            fence = if fenceCloses acc.fence t then null else acc.fence;
          }
        else if opened != null then
          acc
          // {
            inherit n;
            fence = opened;
          }
        else
          acc
          // {
            inherit n;
            marked =
              acc.marked
              ++ lib.optional (hasInfix marker (outsideCode t)) {
                line = n;
                text = t;
              };
          };
    in
    (builtins.foldl' step {
      n = 0;
      fence = null;
      marked = [ ];
    } lines).marked;

  matches = re: s: builtins.filter builtins.isList (builtins.split re s);

  # The leading group is a BOUNDARY, not a figure: a digit run preceded by a digit, `,` or `.` is the
  # tail of a larger number (`1,012`), and reading it would take the tail for the count.
  phraseRe = "(^|[^0-9,.])([0-9]+) tests? across ([0-9]+) suites?";
  ratioRe = "\\./ci#(testsError|tests)[` ]*⇒[` ]*([0-9]+)/([0-9]+)";

  # What a line holds once every span the two forms read is removed, and the first digit left in it.
  # A marked line with ANY digit in its residue is refused (gen-scope's unconsumed-span rule, per
  # line): a list of figure shapes missed backticked digits, an NBSP, a colon and other arrows. The
  # pattern matches exactly when a digit is present; its tail only widens the quoted fragment to the
  # number with its separators and a following `test`/`suite`, so `1,234 tests` is quoted whole.
  residueOf =
    s:
    let
      strip = re: t: lib.concatStrings (builtins.filter builtins.isString (builtins.split re t));
    in
    strip ratioRe (strip phraseRe s);
  unreadRe = "([0-9][0-9,.]*([*_ ]*(tests?|suites?))?)";
  unreadIn =
    s:
    let
      hits = matches unreadRe (residueOf s);
    in
    if hits == [ ] then null else builtins.head (builtins.head hits);

  # Every claim one line makes: { plane; what = "cells" | "suites"; stated; form; note; }.
  claimsOf =
    s:
    lib.concatMap (m: [
      {
        plane = "tests";
        what = "cells";
        stated = lib.toIntBase10 (builtins.elemAt m 1);
        form = "`${builtins.elemAt m 1} tests across ${builtins.elemAt m 2} suites`";
        note = "; the phrase form always reads ./ci#tests";
      }
      {
        plane = "tests";
        what = "suites";
        stated = lib.toIntBase10 (builtins.elemAt m 2);
        form = "`${builtins.elemAt m 1} tests across ${builtins.elemAt m 2} suites`";
        note = "; the phrase form always reads ./ci#tests";
      }
    ]) (matches phraseRe s)
    ++ lib.concatMap (
      m:
      let
        plane = builtins.elemAt m 0;
        form = "`./ci#${plane}` ⇒ `${builtins.elemAt m 1}/${builtins.elemAt m 2}`";
      in
      map (half: {
        inherit plane form;
        note = "";
        what = "cells";
        stated = lib.toIntBase10 half;
      }) (lib.sublist 1 2 m)
    ) (matches ratioRe s);

  # The failures one README text has against `counts` = { <plane> = { cells; suites; }; }.
  judge =
    counts: text:
    lib.concatMap (
      l:
      let
        claims = claimsOf l.text;
        at = "README.md:${toString l.line}";
        unread = unreadIn l.text;
      in
      lib.optional (unread != null)
        "${at} carries ${marker} and a figure this check does not read (`${unread}`). A marked line carries only claims this check reads: write it in one of the two claim forms, or move it off the marked line."
      ++ (
        if claims == [ ] then
          [
            "${at} carries ${marker} but no claim this check reads. Write `<N> tests across <M> suites` or `./ci#tests` ⇒ `<N>/<N>` on that line, or remove the marker."
          ]
        else
          lib.concatMap (
            c:
            let
              actual = counts.${c.plane}.${c.what};
              cells = counts.${c.plane}.cells;
            in
            if cells == 0 then
              [
                "${at} states ${c.form}, but ./ci#${c.plane} collects 0 test-prefixed cells; a claim on an empty plane is nix-unit's 0/0 false pass. Remove the claim, or declare the plane's cells."
              ]
            else if c.stated != actual then
              [
                "${at} states ${toString c.stated} ${c.what} for ./ci#${c.plane} (${c.form}${c.note}); it evaluates to ${toString actual}. Write ${toString actual}."
              ]
            else
              [ ]
          ) claims
      )
    ) (markedLines text);

  countsOf = leafCount: plane: {
    cells = leafCount plane;
    suites = builtins.length (builtins.attrNames plane);
  };

  # ── ARMING: synthetic counts and seeded lines, disjoint from the live README ──
  armCounts = {
    tests = {
      cells = 12;
      suites = 3;
    };
    testsError = {
      cells = 4;
      suites = 1;
    };
  };
  # Each arm states the claims its seed writes and the failures they must produce.
  arms = {
    right-claims-pass = {
      text = "x\nIt runs **12 tests across 3 suites** (`nix-unit --flake ./ci#tests` ⇒ `12/12 successful`; `./ci#testsError` ⇒ `4/4`). ${marker}\n";
      claims = 6;
      failures = 0;
    };
    unmarked-line-is-prose = {
      text = "**99 tests across 99 suites** (`./ci#tests` ⇒ `99/99`)\n";
      claims = 0;
      failures = 0;
    };
    quoted-marker-is-prose = {
      text = "Write `${marker}` on the line: **99 tests across 99 suites**.\n```markdown\n**99 tests across 99 suites** ${marker}\n```\n";
      claims = 0;
      failures = 0;
    };
    marker-after-a-fence-applies = {
      text = "```\nx\n```\n**99 tests across 3 suites** ${marker}\n";
      claims = 2;
      failures = 1;
    };
    # A fence closes only on its own character, in a run at least as long as its opener's.
    longer-fence-holds-a-shorter-run = {
      text = "````markdown\n```\n````\n**99 tests across 3 suites** ${marker}\n";
      claims = 2;
      failures = 1;
    };
    tilde-fence-is-not-closed-by-backticks = {
      text = "~~~\n```\n~~~\n**99 tests across 3 suites** ${marker}\n";
      claims = 2;
      failures = 1;
    };
    # A code span pairs backtick runs of equal length; a lone backtick inside a double-backtick span
    # is code, and the marker after the span is applied.
    code-span-pairs-equal-runs = {
      text = "Quote with `` ` ``: **99 tests across 3 suites** ${marker}\n";
      claims = 2;
      failures = 1;
    };
    # The pairing itself: a double-backtick span does not close on the single backtick inside it, so
    # the marker between the span and a later `c` is outside code. Pairing on any run hides it.
    code-span-does-not-close-on-a-shorter-run = {
      text = "Quote `` a ` b ``: **99 tests across 3 suites** ${marker} `c`\n";
      claims = 2;
      failures = 1;
    };
    perturbed-cell-count-fails = {
      text = "**13 tests across 3 suites** ${marker}\n";
      claims = 2;
      failures = 1;
    };
    perturbed-suite-count-fails = {
      text = "**12 tests across 4 suites** ${marker}\n";
      claims = 2;
      failures = 1;
    };
    perturbed-ratio-total-fails = {
      text = "`./ci#tests` ⇒ `12/13 successful` ${marker}\n";
      claims = 2;
      failures = 1;
    };
    perturbed-error-plane-fails = {
      text = "`./ci#testsError` ⇒ `5/5` ${marker}\n";
      claims = 2;
      failures = 2;
    };
    # `1,012` must not be read as 12: the phrase is anchored on a non-digit, non-separator boundary,
    # and the unread `012 tests` is then refused beside the claimless marker.
    thousands-separator-is-not-read-as-its-tail = {
      text = "**1,012 tests across 3 suites** ${marker}\n";
      claims = 0;
      failures = 2;
    };
    # A figure the grammar does not read, beside one it does, is refused: otherwise the read claim
    # passes and the unread one drifts on a line the author believes is checked.
    unread-bold-split-figure-is-refused = {
      text = "**12** tests across **4** suites (`nix-unit --flake ./ci#tests` ⇒ `12/12 successful`) ${marker}\n";
      claims = 2;
      failures = 1;
    };
    unread-other-arrow-is-refused = {
      text = "**12 tests across 3 suites** (`nix-unit --flake ./ci#tests` → `13/13 successful`) ${marker}\n";
      claims = 2;
      failures = 1;
    };
    unread-ci-command-ratio-is-refused = {
      text = "12 tests across 3 suites (`nix develop ./ci --command ci` ⇒ `13/13 successful`) ${marker}\n";
      claims = 2;
      failures = 1;
    };
    unread-suites-first-order-is-refused = {
      text = "3 suites, 12 tests (`nix-unit --flake ./ci#tests` ⇒ `12/12 successful`) ${marker}\n";
      claims = 2;
      failures = 1;
    };
    # A marked line carries only claims this check reads: ANY digit left once they are read refuses
    # it, whatever stands beside it. A list of figure shapes was measured to miss each seed below.
    bare-number-beside-a-right-claim-is-refused = {
      text = "**12 tests across 3 suites**, measured at 7d85bce on 2026-12-24 ${marker}\n";
      claims = 2;
      failures = 1;
    };
    backticked-digits-are-refused = {
      text = "**12 tests across 3 suites**, of which `13` run here ${marker}\n";
      claims = 2;
      failures = 1;
    };
    nbsp-between-figure-and-word-is-refused = {
      text = "**12 tests across 3 suites** and 13 tests more ${marker}\n";
      claims = 2;
      failures = 1;
    };
    nbsp-entity-between-figure-and-word-is-refused = {
      text = "**12 tests across 3 suites** and 13&nbsp;tests more ${marker}\n";
      claims = 2;
      failures = 1;
    };
    colon-suite-figure-is-refused = {
      text = "**12 tests across 3 suites** (suites: 4) ${marker}\n";
      claims = 2;
      failures = 1;
    };
    colon-test-figure-is-refused = {
      text = "**12 tests across 3 suites** (tests: 13) ${marker}\n";
      claims = 2;
      failures = 1;
    };
    spaced-ratio-after-another-arrow-is-refused = {
      text = "**12 tests across 3 suites** (`nix-unit --flake ./ci#tests` → `13 / 13`) ${marker}\n";
      claims = 2;
      failures = 1;
    };
    spaced-ratio-after-a-long-arrow-is-refused = {
      text = "**12 tests across 3 suites** (`nix-unit --flake ./ci#tests` ⟹ `13 / 13`) ${marker}\n";
      claims = 2;
      failures = 1;
    };
    suite-count-wording-is-refused = {
      text = "**12 tests across 3 suites**, suite count 4 ${marker}\n";
      claims = 2;
      failures = 1;
    };
    claimless-marker-fails = {
      text = "A suite of twelve tests. ${marker}\n";
      claims = 0;
      failures = 1;
    };
    # A repository that declares no error plane, claiming the `0/0` nix-unit would print.
    empty-plane-claim-fails = {
      counts = armCounts // {
        testsError = {
          cells = 0;
          suites = 0;
        };
      };
      text = "`./ci#testsError` ⇒ `0/0` ${marker}\n";
      claims = 2;
      failures = 2;
    };
  };
  # Each arm is held to the claims READ as well as the failures found: a form whose pattern stops
  # matching turns a mismatch into a claimless marker, which still fails, so a failure count alone
  # cannot see a dead pattern.
  armState = lib.mapAttrs (_: a: {
    claims = builtins.length (lib.concatMap (l: claimsOf l.text) (markedLines a.text));
    failures = builtins.length (judge (a.counts or armCounts) a.text);
  }) arms;
  armsFailed = builtins.filter (
    k:
    armState.${k} != {
      inherit (arms.${k}) claims failures;
    }
  ) (builtins.attrNames arms);
in
{
  # The arms and their readings, for the harness's own suite (`ci/tests/readme-test-counts.nix`),
  # which holds each arm by name: the harness README quotes the marker only inside code, so the
  # harness never builds this check on itself and its arming would otherwise run in no harness CI.
  inherit
    marker
    arms
    armState
    armsFailed
    ;

  # The switch the flake module reads: does this tree's README carry the marker outside code. The
  # whole-file `hasInfix` first, so a README that never mentions it pays one linear scan.
  markedIn =
    root:
    let
      readme = root + "/README.md";
      text = builtins.readFile readme;
    in
    builtins.pathExists readme && hasInfix marker text && markedLines text != [ ];

  check =
    {
      pkgs,
      name,
      root,
      tests,
      testsError,
      leafCount,
    }:
    let
      text = builtins.readFile (root + "/README.md");
      counts = {
        tests = countsOf leafCount tests;
        testsError = countsOf leafCount testsError;
      };
      failures = judge counts text;
      allOk = failures == [ ] && armsFailed == [ ];
      report = builtins.toJSON {
        inherit counts allOk;
        lines = map (l: {
          inherit (l) line;
          claims = claimsOf l.text;
        }) (markedLines text);
        inherit failures;
        arming = armState;
        armsFailed = armsFailed;
      };
    in
    pkgs.runCommand "${name}-readme-test-counts"
      {
        inherit report;
        passAsFile = [ "report" ];
      }
      ''
        echo "── ${name}-readme-test-counts ──"
        cat "$reportPath"
        echo
        ${lib.optionalString (!allOk) ''
          ${lib.optionalString (failures != [ ]) ''
            echo "README TEST COUNTS — ${toString (builtins.length failures)} claim(s) disagree with this ci's evaluation:" >&2
            ${lib.concatMapStrings (f: "echo ${lib.escapeShellArg f} >&2\n") failures}
          ''}
          ${lib.optionalString (armsFailed != [ ]) ''
            echo "README TEST COUNTS — ARMING: ${toString (builtins.length armsFailed)} seeded arm(s) stopped firing:" >&2
            ${lib.concatMapStrings (
              k:
              "echo ${lib.escapeShellArg "arming ${k}: the judge no longer discriminates the state its seed encodes; repair the predicate, never the seed."} >&2\n"
            ) armsFailed}
          ''}
          exit 1
        ''}
        cp "$reportPath" "$out"
      '';
}

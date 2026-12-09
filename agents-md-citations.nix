# Oracle for the AGENTS.md CITATION-BINDING invariant.
#
# INVARIANT: inside the region a sheet DECLARES, every backticked span that claims a citation
# vocabulary must resolve against this repository's own tree. Everything outside the declaration
# is prose and is not this check's business.
#
# THE REGION is the lines between `<!-- gen-citations:begin -->` and `<!-- gen-citations:end -->`,
# and it must be a whole ATX section. A citation anywhere else in the sheet, its scope, exports and
# entry-point tables included, is NOT checked: it can drift and this check stays green.
#
# WHY. A capability sheet is trusted because it is code-derived, and nothing holds it there: a row
# is a measurement pinned at a rev, and when the code moves nothing re-reads it. The half that
# HIDES the falsity is the citation, not the prose — a reader who follows a drifted coordinate
# lands on code that neither confirms nor refutes the row, and concludes it is merely imprecise
# rather than false. A false claim whose citation resolves is arguable; a false claim whose
# citation dangles is undetectable by the one reader who tried to check it.
#
# ★ WHY A DECLARED REGION AND NOT THE WHOLE DOCUMENT. A sheet legitimately names artefacts that do
# not exist — an arming run over a probe that was written, left untracked and deleted; a
# deliberately broken former spelling of a cell. Those are true sentences naming absent things and
# they are SHAPE-IDENTICAL to a stale citation, so a predicate that discovers its own subject
# cannot tell them apart. Over a whole sheet the measured false-positive rate is 43-57%. The
# declaration drives it to zero, and it is the shipped exemplar's own move: `agents-md-hub-inputs`
# takes a marker-delimited window first, structural rather than line-numbered, precisely so a
# second fence cannot be picked up by accident.
#
# ★ WHAT THIS DOES NOT DO, stated so no reader assumes it: it does not decide whether a claim is
# TRUE. It decides whether the evidence the claim offers still EXISTS. Truth is carried where it
# already is — by the `Tests:` anchor, whose named cells re-verify on every run instead of resting
# on a one-time eval. This check makes that anchor load-bearing by refusing to let it dangle.
#
# ★ A BARE COORDINATE STATES NO CONTENT, SO IT IS REFUSED. `path.nix:N` could be checked only for
# `N <= linecount`: a body that moved while the old number stays in range read green, and no
# predicate over a position can tell a moved body from an unmoved one. The ANCHORED COORDINATE
# `path.nix:N:ident` (or `path.nix:N-M:ident`) attaches a content predicate — `ident` must occur as
# a WHOLE IDENTIFIER on line N, the FIRST line of a range — and a red names every line the anchor
# now sits on, which is the repair. So the bare form (`path.nix:N`, `:N-M`, or a list) is refused
# by its FORM, in range or not, and so is a PATH-LESS coordinate, a span opening with `:` and a
# digit (`:18`, `:118-120`, the continuation after a cited path), or a LINE:COLUMN pair (`48:39`),
# which names a position and not even a file. The admitted forms are the anchored coordinate and the
# name citation below. A value opening with `:` and a digit (a port, `:8080`) is refused too, and
# so is a value written exactly `N:M` (a ratio `16:9`, a clock `12:30`). Such a value reds by name;
# write it outside backticks or with a word.
#
# ★ WHAT THE REFUSAL DOES NOT REACH, named so a green is not read as "no line numbers here". It
# refuses those SPAN SHAPES, not line-number citation as such. These stay admitted and unverified:
#   · DE-CITATION: a span with its backticks removed is in no bucket at all, and so is
#     `path.nix` followed by "line N" in prose.
#   · FAMILY ABSORPTION: a space, `*`, `{`, `,`, `|` or `…` inside the backticks (`path.nix :N`)
#     makes the span a family.
#   · A BARE NUMERAL OR RANGE (`25,28`, `47-63`): shape-identical to a value, so refusing it would
#     red values.
#   · A LINE:COLUMN RANGE OR TRIPLE (`48:39-50:33`, `10:05:30`): only the exact pair `N:M` is
#     refused, because a longer digit-colon span can be a value.
#   · AN UNBACKTICKED COORDINATE, a cross-repository one included: the classifier reads backticked
#     spans only, and a scan of unbackticked text was measured at 79% false reds.
#   · A NON-`.nix` TARGET (`README.md:N`): the excluded axis, stated at the classification below.
# Only a BACKTICKED span on a `.nix` path is verified. An anchored-looking span outside that
# (`README.md:N:ident`, an unbackticked `other-repo/lib/x.nix:N:ident`) shares the verified form's
# syntax and is checked by nothing.
#
# ★ A NAME CITATION `path.nix:name` CLAIMS A DEFINITION, NOT AN OCCURRENCE: it resolves only on a
# line where the name stands in a BINDER position, so a mention in prose, a use site or a builtin
# does not resolve it. The binder forms, the fail-closed forms and the fail-open residual are stated
# at `binds` in the classifier. By default (`anchorAtBinder = false`) a use site is cited as the
# anchored coordinate above, which stays an occurrence check because it claims a location, not a
# definition; under `anchorAtBinder = true` the anchored coordinate is a binder check too.
#
# ★ WHAT THE ANCHOR DOES NOT BUY, stated so no reader over-reads a green. The predicate is
# "this identifier is on that line", so it is exactly as strong as the anchor is rare:
#   · MULTIPLICITY. An anchor that occurs on several lines false-greens any move that lands one of
#     its other occurrences on N. Measured on this repository at `055d325`: with
#     `flakeModule.nix:560:common_dir` cited, 16 lines inserted above `flakeModule.nix:544` put a
#     different `common_dir` line at 560 and the span stayed GREEN, while 15 lines reds it. The
#     row cited the `mv -f`, and `mv` would have caught both.
#     `anchorAtBinder` (opt-in, below) NARROWS this and the MOVED RANGE — a binding shifted while
#     the old first line still mentions its name — from every occurrence to binders, by requiring
#     line N to BIND the anchor. It does not close it: a name bound on several lines (`a.x = 1;`
#     and `b.x = 2;`) still false-greens a move that lands its OTHER binder on N. It is opt-in
#     because it reds every use-site anchor, a citation of a location this form admits.
#   · NO LEXICAL CONTEXT. A whole-identifier occurrence in a COMMENT or a STRING satisfies it, and
#     so does a Nix KEYWORD (`inherit`), which carries almost no content.
# So choose the token the row is ABOUT, and the rarer the better. The only claim this makes: an
# anchored span is green only if its bare form would be AND its anchor is on line N, so its
# greens are a subset of the bare form's and it never admits what the bare form refuses.
#
# ★ WHY A DERIVATION RATHER THAN A `nix-unit` CELL, since the ecosystem binds documents both ways.
# The route is not the reason; the SUBJECT is. This check's subject is a FILE TREE, not a value: it
# reads the whole tracked file list to resolve paths and count lines, and every `.nix` under `ci/`
# or `tests/` — NOT `lib/` — to resolve cell names. In a
# pure cell that whole corpus read lands at FLAKE-EVALUATION time, so every consumer's `nix flake
# show` pays for a documentation guard; in a derivation it lands when the check is BUILT, which is
# where a guard over a tree belongs. The cost of choosing this, because it is not free: the
# ecosystem's arming law — 0/0 is a false pass, a control not named `test-control-*` is never
# collected — does not reach a shell check, whose controls are `if` blocks no counter sees. What
# replaces it is the acceptance table, whose every RED was driven and read.
#
# The core predicates are ABSENCES, and an absence proves nothing without a live control: a scan
# over a missing sheet, an undeclared region or a vanished suite corpus passes exactly as loudly as
# a clean one. Each is preceded by a positive control on the same artefact in the same run.
{
  pkgs,
  name,
  # The repository root, and it is `inputs.self.sourceInfo.outPath` — NEVER `outPath`. Under the
  # `?dir=ci` layout every consumer uses, the latter is `<root>/ci`, so the sheet and the corpus
  # would both be looked for one directory down and the whole check would resolve nothing.
  # `readroots.nix` states the same ground for the same reason.
  root,
  # The consumer's DECLARED SHEET OBLIGATION, out of band from the file. "owed" (the default, and
  # the invariant: absence of a declaration yields the refusing arm) means a non-empty AGENTS.md
  # must exist and its region must pass; "not-owed" means NO entry named AGENTS.md may exist at
  # the repository root (a file empty or not, a symlink live or dangling, a directory), and the
  # check reads that declaration as its subject; "instructions" means the root AGENTS.md is an
  # agent-INSTRUCTIONS file, not a capability sheet, so it must exist non-empty and is not read
  # for a region. There is no fourth value and no silent arm: a declaration the tree contradicts
  # is refused in every direction.
  sheet ? "owed",
  # OPT-IN: an anchored coordinate `path.nix:N[-M]:ident` resolves only when line N BINDS ident
  # (`binds` in the classifier), not merely mentions it. This narrows the MULTIPLICITY and
  # moved-range false greens stated above to a second binder of the same name, at the price of every
  # use-site anchor: one cited as a location rather than a definition reds. Default false, today's
  # occurrence predicate, because live sheets cite use sites in this form. TRANSITIONAL: the flag is
  # removed when the default flips, which waits on the members re-anchoring their use-site rows or
  # on a separate use-site citation form.
  anchorAtBinder ? false,
}:
let
  # The classifier lives in its own store path rather than a heredoc inside the builder: a heredoc
  # terminator's column depends on how Nix strips this file's indentation, which couples the
  # program's correctness to its formatting.
  classify = pkgs.writeText "agents-md-citations.awk" ''
    # ── the citation binding, in one pass over the declared region ──
    # Called with -v ROOT= -v NAME= -v SHEET= -v FILELIST= -v NIXLIST=. Everything happens in
    # BEGIN: the inputs are read explicitly by name, so there is no record loop to reason about.
    function die(m) { print m > "/dev/stderr"; exit 1 }

    function linecount(f,   p, l, n) {
      if (f in LC) return LC[f]
      p = ROOT "/" f; n = 0
      while ((getline l < p) > 0) n++
      close(p)
      LC[f] = n
      return n
    }

    function hasname(f, nm,   p, l, got) {
      p = ROOT "/" f; got = 0
      while ((getline l < p) > 0) if (binds(l, nm)) { got = 1; break }
      close(p)
      return got
    }

    # ★ A NAME CITATION CLAIMS A DEFINITION, SO IT RESOLVES ON A BINDER, NEVER ON A MENTION.
    # `path.nix:name` reads "name is BOUND in path" — the form is called a binding anchor and its
    # failure `no-such-binding` — and the evidence it offers is the binding. A mention in a comment
    # or a string is not that evidence: with the binding renamed, header prose still saying the
    # old name kept the citation green. The boundary is `wholeword`'s; what is added is the
    # POSITION, read line-locally and syntactically. nm is a binder on a line when:
    #   · (i)   the line is a one-line `inherit` and nm is among the names after the optional
    #           `(source)` and before the `;` — never the source, never a trailing comment;
    #   · (ii)  nm is followed by `=` (not `==`), at ANY component of the left-hand attrpath, quoted
    #           or not, because `a.nm = v` is `a = { nm = v; }`;
    #   · (iii) nm is followed by `?` and preceded by `{`, `,` or only whitespace — a formal with a
    #           default, and not the hasAttr operator `x ? nm` or `nm ? attr`;
    #   · (iv)  nm stands alone on its line followed by `,` — a formal in the formatter's
    #           one-per-line layout.
    # Test (ii) is a whole word followed by `=`, and that is ALL it tests: a shell `nm=` inside a
    # Nix string satisfies it exactly as a Nix binding does, because a line-local reader cannot
    # tell the two apart. It is admitted as that syntactic coincidence, not as "a definition in
    # the program the file ships" — which would equally admit a devshell command's
    # `name = "repl";`, a string value this refuses.
    #
    # FAIL-CLOSED, each a red naming the span and never a false green: a lambda formal `nm:`, a
    # multi-line `inherit`, a one-line formal set `{ a, nm, ... }:`, `nm@{` and `{ … }@nm`, a
    # binding whose `=` sits on the next line, and a dynamic attr `''${nm} =`.
    #
    # ★ THE RESIDUAL, FAIL-OPEN, stated so no reader over-reads a green. The test is binder-SHAPED
    # text, so (a) binder-shaped text inside a COMMENT or a STRING resolves — `# nm = …`,
    # `[ "$nm" = x ]`, `core.nm=false`, `"''${nm?}"` — and (b) ANY binder of nm anywhere in the
    # file resolves, not necessarily the one the row means. This is the "occurs somewhere" class,
    # narrowed from every word to binder-shaped text; it is not closed.
    #
    # ★ BY DEFAULT (`anchorAtBinder = false`) THE ANCHORED COORDINATE DOES NOT USE THIS.
    # `path.nix:N:ident` claims a LOCATION — ident is on line N — and a use site or a builtin is a
    # legitimate anchor there. The two forms share the boundary and differ in the site predicate
    # because they make different claims; by default the anchored form is not a stricter spelling of
    # the name form, and a USE SITE is cited in the anchored form. Under `anchorAtBinder = true` it
    # does use this: line N must bind ident.
    function binds(l, nm,   o, k, before, rest, t) {
      if (l ~ /^[ \t]*inherit[ \t(]/ && index(l, ";") > 0) {
        t = l
        sub(/^[ \t]*inherit[ \t]*(\([^)]*\))?/, "", t)
        sub(/;.*/, "", t)
        return wholeword(t, nm)
      }
      o = 1
      while ((k = index(substr(l, o), nm)) > 0) {
        k += o - 1
        before = (k > 1) ? substr(l, k - 1, 1) : ""
        rest = substr(l, k + length(nm))
        if (before !~ IDCH && substr(rest, 1, 1) !~ IDCH) {
          if (rest ~ /^"?(\.[A-Za-z0-9_'"-]+)*[ \t]*=([^=]|$)/) return 1
          if (rest ~ /^[ \t]*\?/ && substr(l, 1, k - 1) ~ /(^[ \t]*|[{,][ \t]*)$/) return 1
          if (rest ~ /^[ \t]*,[ \t]*$/ && substr(l, 1, k - 1) ~ /^[ \t]*$/) return 1
        }
        o = k + 1
      }
      return 0
    }

    # ★ A CITED NAME RESOLVES AS A WHOLE IDENTIFIER, NEVER AS A SUBSTRING — a cell, a binding
    # anchor and an anchored coordinate alike, which is why this is one BOUNDARY and not three; a
    # binding anchor adds its site predicate on top of it (`binds`, above). `index()` answers "does this
    # line contain these characters", a different question from "does this line name this thing":
    # `test-foo` is a substring of `test-foo-bar` and `strip` of `strips`, so a citation that is
    # truncated, renamed-by-suffix or commented out resolved against the name that REPLACED it —
    # the exact drift this check exists to catch, surviving in the one shape it cannot announce.
    # An occurrence bounded on both sides by something outside the name's own alphabet is the
    # name itself and not a fragment of a longer one. The ends of the line count as boundaries,
    # which is why the empty string is tested against IDCH rather than special-cased.
    function wholeword(l, nm,   o, k, before, after) {
      o = 1
      while ((k = index(substr(l, o), nm)) > 0) {
        k += o - 1
        before = (k > 1) ? substr(l, k - 1, 1) : ""
        after = substr(l, k + length(nm), 1)
        if (before !~ IDCH && after !~ IDCH) return 1
        o = k + 1
      }
      return 0
    }

    # The suite names a file DECLARES, as a space-fenced string for membership testing. A suite is
    # an attribute under `flake.tests` or `flake.testsError`, and the corpus writes that path four
    # ways — `tests.s.test-x`, `tests.s = {`, `tests."s" = {`, `testsError.s` — which the optional
    # quote and the bounded name cover as one. The fifth spelling, `tests = { s = {`, carries the
    # suite on a line of its own and is NOT recognised; that is what the empty-set fallback at the
    # use site is for, and why this returns the set rather than a verdict.
    #
    # ★ A SUITE IS DECLARED BY A DECLARATION, NEVER BY A MENTION — which is why DECLRE is anchored
    # at the LINE START and the name is taken after the LAST dot rather than the first. Left
    # unanchored, `match()` accepted the path anywhere on the line, so a suite named in a COMMENT
    # counted as declared and widened SUI. That is the fail-open direction: a wider SUI is exactly
    # what lets a wrong-suite citation resolve, and this arm is the qualifier's only evidence.
    # Measured over the 568-file corpus this check reads: 1816 lines carry a match, 0 mid-token,
    # 4 inside comments across 3 files — and exactly ONE of those changes the set, because the
    # other two name a suite their own file also declares for real. `gen-scope/ci/tests-error.nix`
    # declared 17 suites and declares 16: it loses `minting`, whose cells live in `tests/mint.nix`
    # and which it only ever named in prose. Live consequence 0, and that zero is the result.
    #
    # The prefix is a dotted path of WHOLE identifiers rather than a literal `flake.`, because
    # `config.flake.` is already in the corpus on 18 lines and a spelling this MISSES costs more
    # than one it admits: a file left with a non-empty but INCOMPLETE set false-REDS a correct
    # citation, where a file left with an empty one merely falls back to failing open. Whole
    # identifiers are what keep a line-initial `mytests.s` out on the same reading.
    function suitesof(fl, n,   i, t, out) {
      out = ""
      for (i = 1; i <= n; i++)
        if (match(fl[i], DECLRE)) {
          t = substr(fl[i], RSTART, RLENGTH)
          gsub(/"/, "", t)
          sub(/^.*\./, "", t)
          out = out " " t " "
        }
      return out
    }

    # ★ EXACT-FIRST, THEN SUFFIX, AND THE SUFFIX HALF IS FAIL-CLOSED. Suffix resolution is what
    # lets a bare `x.nix` resolve inside a section that names its directory, and it is NOT a
    # function: `flake.nix`, `default.nix` and `carrier.nix` routinely answer to two or three
    # tracked files. A tracked path from the root is unique by construction, so an exact hit is
    # the one the author wrote — and exact-first is what makes the rule TOTAL, because it leaves
    # every RED a spelling that resolves. Only when no tracked file has that exact path does the
    # fallback run, and then EVERY candidate must resolve or the span is red, naming each with its
    # own diagnosis. Without the fail-closed half a drifted coordinate is covered by a longer
    # namesake elsewhere in the tree, which is silence becoming access.
    function candidates(p, out,   i, n, f, j, t) {
      n = 0
      for (i in out) delete out[i]
      if (p in ISFILE) { out[1] = p; return 1 }
      for (i = 1; i <= NFILES; i++) {
        f = FILES[i]
        if (length(f) > length(p) && substr(f, length(f) - length(p)) == "/" p) out[++n] = f
      }
      for (i = 2; i <= n; i++) {          # insertion sort: candidate lists are 1-3 long
        t = out[i]
        for (j = i - 1; j >= 1 && out[j] > t; j--) out[j + 1] = out[j]
        out[j + 1] = t
      }
      return n
    }

    # A range is checked at its HIGHEST endpoint, and a LIST at the highest of every element —
    # the arm a first-endpoint check misses when a file shrinks under a citation that straddles
    # its old end.
    function maxline(spec,   parts, i, n, e, a, b, m) {
      n = split(spec, parts, /, ?/)
      m = 0
      for (i = 1; i <= n; i++) {
        e = parts[i]
        # HIGHEST, not second: `60-900` and `900-60` name the same two lines, and taking the
        # second endpoint made the reversed spelling FAIL-OPEN — exit 0, silent, on a range whose
        # forward form reds. (Three endpoints already red as unclassified, so this is the whole
        # of it.) Live incidence when it was found: 0 of 107 ranges across the 22 regions.
        if (index(e, "-") > 0) { split(e, a, "-"); b = (a[1] + 0 > a[2] + 0) ? a[1] + 0 : a[2] + 0 } else b = e + 0
        if (b > m) m = b
      }
      return m
    }

    # One candidate's verdict, as the token that goes inside the parentheses.
    # An anchored coordinate's `arg` is `first SUBSEP highest SUBSEP ident`. The range is bounded
    # at its highest endpoint exactly as a bare one is, BEFORE the anchor is read, so a span past
    # the end of the file says so rather than that its line lacks the anchor.
    function verdict(f, kind, arg,   n, q) {
      if (kind == "coord") {
        n = linecount(f)
        return (arg + 0 <= n) ? "ok" : ("file-has-" n "-lines")
      }
      if (kind == "acoord") {
        split(arg, q, SUBSEP); n = linecount(f)
        if (q[2] + 0 > n) return "file-has-" n "-lines"
        if (BINDER) return online(f, q[1] + 0, q[3]) ? "ok" : ("binder-not-on-line" anchorlines(f, q[3]))
        return online(f, q[1] + 0, q[3]) ? "ok" : ("anchor-not-on-line" anchorlines(f, q[3]))
      }
      return hasname(f, arg) ? "ok" : "no-such-binding"
    }

    function online(f, ln, nm,   p, l, k, got) {
      p = ROOT "/" f; k = 0; got = 0
      while ((getline l < p) > 0) if (++k == ln) { got = BINDER ? binds(l, nm) : wholeword(l, nm); break }
      close(p)
      return got
    }

    # The repair hint: every line the anchor now sits on (under BINDER, every line binding it), or
    # that it sits on none.
    function anchorlines(f, nm,   p, l, k, out) {
      p = ROOT "/" f; k = 0; out = ""
      while ((getline l < p) > 0) { k++; if (BINDER ? binds(l, nm) : wholeword(l, nm)) out = out (out == "" ? ":" : ",") k }
      close(p)
      return (out == "" ? ";anchor-absent" : ";anchor-at" out)
    }

    # Resolve a path-bearing span. Returns "" when it resolves, else the parenthetical diagnosis.
    function resolve(p, kind, arg, cands,   n, i, v, bad, parts) {
      n = candidates(p, cands)
      if (n == 0) return "(no-such-file)"
      if (n == 1) { v = verdict(cands[1], kind, arg); return (v == "ok") ? "" : "(" v ")" }
      bad = 0; parts = ""
      for (i = 1; i <= n; i++) {
        v = verdict(cands[i], kind, arg)
        if (v != "ok") bad = 1
        parts = parts (i > 1 ? "," : "") cands[i] "(" v ")"
      }
      return bad ? "(ambiguous-suffix:" parts ")" : ""
    }

    function join(arr, n,   i, s) {
      s = ""
      for (i = 1; i <= n; i++) s = s (i > 1 ? ", " : "") arr[i]
      return s
    }

    BEGIN {
      # ── the recognisers, anchored at BOTH ends and pairwise disjoint ──
      # Anchoring is what makes the UNCLASSIFIED disposition reachable at all: an unanchored
      # coordinate arm accepts `x.nix:12.` as a valid coordinate, and the check then reports on a
      # span it never parsed.
      #
      # PATHRE is the PATH ALPHABET, and it is the only guard standing between a family and a
      # false red — so it is stated rather than left implicit. It admits no space, `*`, `…`, `{`,
      # `,` or `|`, so a family cannot match a recogniser BY CONSTRUCTION rather than by ordering.
      # (Shape 5's comma sits after the `:`, in the coordinate part, never in the path.) It ends
      # in `.nix` so a recogniser cannot fire on a prose span — `AGENTS.md`, `readDir`, `lib.fix`
      # — which is what keeps the prose disposition reachable and the check usable.
      #
      # Disjointness, span by span: a cell name may not contain `.nix`; a file path may not
      # contain `:`; the first character after a coordinate's `:` is a digit and an anchor's is
      # not; a list needs a comma no other shape admits; and an anchored coordinate starts with a
      # digit after its first `:` and carries a second `:` that no coordinate or list admits.
      # PLESSRE, the path-less coordinate, has two arms. The `:`-digit arm is a PREFIX and not a
      # whole shape, because every span it matches is refused alike. A value opening with `:` and
      # a digit (a port, `:8080`) is refused too, and so is a value written exactly `N:M` (a
      # ratio `16:9`, a clock `12:30`). Such a value reds by name; write it outside backticks or
      # with a word. The LINE:COLUMN arm is a WHOLE shape, because a longer digit-colon span
      # (`10:05:30`) can be a value. Both are disjoint from the rest: no cell name or path opens
      # with `:`, and a line:column pair carries no `.nix` and no `test-`.
      PATHRE   = "[A-Za-z0-9_./+-]*[A-Za-z0-9_+-]\\.nix"
      CELLRE   = "^([A-Za-z0-9_-]+\\.)?test-[A-Za-z0-9_'-]+$"
      FILERE   = "^" PATHRE "$"
      COORDRE  = "^" PATHRE ":[0-9]+(-[0-9]+)?$"
      ANCHORRE = "^" PATHRE ":[A-Za-z_'][A-Za-z0-9_'-]*$"
      LISTRE   = "^" PATHRE ":[0-9]+(-[0-9]+)?(, ?[0-9]+(-[0-9]+)?)+$"
      ACOORDRE = "^" PATHRE ":[0-9]+(-[0-9]+)?:[A-Za-z_'][A-Za-z0-9_'-]*$"
      PLESSRE  = "^(:[0-9]|[0-9]+:[0-9]+$)"
      # The name alphabet, as a one-character class: the boundary `wholeword` reads. It is
      # CELLRE's own trailing class and ANCHORRE's, and those are the SAME set — which is what
      # lets one boundary serve both recognisers. All three have to stay the same set or a legal
      # cell or binding name becomes unresolvable at its own spelling.
      IDCH     = "[A-Za-z0-9_'-]"
      DECLRE   = "^[ \t]*([A-Za-z0-9_-]+\\.)*tests(Error)?\\.\"?[A-Za-z0-9_-]+"
      BEGINM   = "<!-- gen-citations:begin -->"
      ENDM     = "<!-- gen-citations:end -->"

      while ((getline l < FILELIST) > 0) { FILES[++NFILES] = l; ISFILE[l] = 1 }
      close(FILELIST)
      while ((getline l < NIXLIST) > 0) NIXF[++NNIX] = l
      close(NIXLIST)
      while ((getline l < SHEET) > 0) L[++NL] = l
      close(SHEET)

      # ── control: a region is DECLARED. A guard with no subject must not read clean ──
      for (i = 1; i <= NL; i++) {
        t = L[i]; sub(/^[ \t]+/, "", t); sub(/[ \t]+$/, "", t)
        if (t == BEGINM) { nb++; B = i }
        if (t == ENDM)   { ne++; E = i }
      }
      if (nb != 1 || ne != 1 || E <= B)
        die("CONTROL FAILED: AGENTS.md declares no well-formed " BEGINM "/" ENDM " region")

      # ── control: BOTH SEAMS ARE BOUND, so the region is a whole ATX section ──
      # Without this the cheapest way to make a red sheet green is to move the row one line past
      # a marker, and nothing says so. Binding one seam leaves the escape alive on the other.
      # Section alignment also makes the escape an ACT: to take a citation out of the guard you
      # must give it its own section, a visible structural edit rather than an invisible one-line
      # move. The predicate is heading-NAME-agnostic, because heading names differ across sheets.
      for (i = B - 1; i >= 1 && L[i] ~ /^[ \t]*$/; i--) ;
      if (i < 1)
        die("CONTROL FAILED: AGENTS.md declares no well-formed " BEGINM "/" ENDM " region")
      if (L[i] !~ /^#{1,6} /) {
        print "CONTROL FAILED: content precedes " BEGINM " after the section heading" > "/dev/stderr"
        print "  line " i ": " L[i] > "/dev/stderr"
        print "  The region is a whole ATX section. Move the line above the heading, or inside the region." > "/dev/stderr"
        exit 1
      }
      for (i = E + 1; i <= NL && L[i] ~ /^[ \t]*$/; i++) ;
      if (i <= NL && L[i] !~ /^#{1,6} /) {
        print "CONTROL FAILED: content follows " ENDM " before the next heading" > "/dev/stderr"
        print "  line " i ": " L[i] > "/dev/stderr"
        print "  The region is a whole ATX section. Move the line inside the region, or give it its own heading." > "/dev/stderr"
        exit 1
      }

      # ── control: the region is NON-EMPTY. An empty domain satisfies every universal ──
      empty = 1
      for (i = B + 1; i < E; i++) if (L[i] !~ /^[ \t]*$/) { empty = 0; break }
      if (empty)
        die("CONTROL FAILED: AGENTS.md declares no non-empty " BEGINM "/" ENDM " region")

      # ── classification, TOTAL over the region's backticked spans ──
      # Four dispositions, applied in THIS order, each carrying the negation of the ones above it,
      # so the partition is disjoint as well as total. ★ CLASSIFICATION RUNS FIRST, and the order
      # is load-bearing: a coordinate list contains a comma, so a family-first order swallows it —
      # silently, while every line it names resolves. Two outcomes on one span, exit 0 silent
      # against exit 1 named, decided by nothing but the order these tests are written in.
      #
      # ★ THE FAIL-OPEN THIS KEEPS, NAMED AND BOUNDED. A span naming an artefact WITHOUT writing
      # `test-` or `.nix` is read as prose. Widening the candidate predicate to catch it (a `/`,
      # say) sweeps in `./ci#tests` and every path-shaped prose span, which is the
      # discovered-subject failure the declared region exists to refuse.
      #
      # STRUCK, and kept legible because it was this hole's stated bound: "the guarantee is
      # therefore: every span inside the region that CLAIMS a citation vocabulary is either
      # resolved or named." That is FALSE, and on live spans — `README.md:134`,
      # `ci/perf-bench.sh:NS`, `/home/sini/.config/git/ignore:22` each name a file that EXISTS and
      # each read as a coordinate to any human, yet each is filed as prose and is therefore
      # neither resolved nor named. THE EXCLUDED AXIS IS THE ARTEFACT'S EXTENSION: the candidate
      # predicate is `test-` or `.nix`, so a citation into a non-`.nix` file is invisible to this
      # check however citation-shaped it looks.
      #
      # The guarantee ranges over CLASSIFIED CITATIONS, not over every span a reader would call
      # one: every span inside the region that names a `.nix` path or a `test-` cell is either
      # resolved or named. Not: every span is checked, and not: every citation is checked.
      for (i = B + 1; i < E; i++) {
        s = L[i]
        while (match(s, /`[^`]+`/)) {
          span = substr(s, RSTART + 1, RLENGTH - 2)
          s = substr(s, RSTART + RLENGTH)

          # ★ THE QUEUE IS KEYED ON THE SPAN, NOT THE BARE CELL. `a.test-x` and `b.test-x` are two
          # different claims, and keying on the cell collapsed them into one verdict — whichever
          # was cited first decided both.
          if (span ~ CELLRE) {
            nCells++
            if (!(span in CELLSEEN)) {
              CELLSEEN[span] = 1; CELLQ[++nCellQ] = span
              p = index(span, ".")
              CELLNAME[span] = (p > 0) ? substr(span, p + 1) : span
              CELLSUITE[span] = (p > 0) ? substr(span, 1, p - 1) : ""
            }
          }
          else if (span ~ FILERE) {
            nFiles++
            if (candidates(span, C) == 0 && !(span in SEEN)) { SEEN[span] = 1; badFiles[++nBadF] = span }
          }
          else if (span ~ COORDRE || span ~ LISTRE) {
            if (!(span in BARESEEN)) { BARESEEN[span] = 1; bare[++nBare] = span }
            if (span ~ LISTRE) nList++; else nCoords++
            p = index(span, ":")
            d = resolve(substr(span, 1, p - 1), "coord", maxline(substr(span, p + 1)), C)
            if (d != "" && !((span d) in SEEN)) { SEEN[span d] = 1; badCoords[++nBadC] = span d }
          }
          else if (span ~ ACOORDRE) {
            nACoords++
            p = index(span, ":"); rest = substr(span, p + 1); r = index(rest, ":")
            ln = substr(rest, 1, r - 1); split(ln, rg, "-")
            d = resolve(substr(span, 1, p - 1), "acoord", rg[1] SUBSEP maxline(ln) SUBSEP substr(rest, r + 1), C)
            if (d != "" && !((span d) in SEEN)) { SEEN[span d] = 1; badACoords[++nBadAC] = span d }
          }
          else if (span ~ ANCHORRE) {
            nAnchors++
            p = index(span, ":")
            d = resolve(substr(span, 1, p - 1), "anchor", substr(span, p + 1), C)
            if (d != "" && !((span d) in SEEN)) { SEEN[span d] = 1; badAnchors[++nBadA] = span d }
          }
          # Before the family test, which a path-less list (`:13, :18`) would otherwise satisfy.
          else if (span ~ PLESSRE) {
            nPless++
            if (!(span in BARESEEN)) { BARESEEN[span] = 1; bare[++nBare] = span }
          }
          else if (span ~ /[ *{,|]/ || index(span, "…") > 0) nFamily++
          else if (index(span, "test-") > 0 || index(span, ".nix") > 0) {
            if (!(span in SEEN)) { SEEN[span] = 1; unc[++nUnc] = span }
          }
          else nProse++
        }
      }

      # ── control: the region carries at least one CLASSIFIED citation ──
      # A region declaring itself and asserting nothing is a green over an empty domain — the same
      # vacuous pass the sheet-level control above refuses, one scope in. `family` and `prose` are
      # excluded deliberately: `family` is the RESIDUAL disposition, so counting it would let a
      # region satisfy the rule with a code fragment (one live region's entire `family` is the Nix
      # lambda `_: [ ]`).
      #
      # ★ THE `nUnc` CONJUNCT IS AN ORDERING, NOT AN EXEMPTION. A region whose only
      # citation-shaped spans are UNCLASSIFIED already reds, with the span NAMED — and `die` here
      # would preempt the summary, the named span and the repair alike, replacing a true and
      # actionable diagnostic with a message that is false on that input. `classified == 0` is
      # compatible with no other drift disposition, because each forces a classified counter above
      # zero by construction: badFiles ⇒ nFiles > 0, badCoords ⇒ nCoords + nList > 0,
      # badACoords ⇒ nACoords > 0, badAnchors ⇒ nAnchors > 0, badCells and badSuites ⇒
      # nCells > 0, a bare coordinate ⇒ nCoords + nList > 0. So this is one conjunct and not a
      # class, and the verdict is exit 1 either way — what it decides is which of two true things
      # the operator is told. A path-less coordinate forces no classified counter, so `nPless` is
      # the second conjunct of the same ordering: a region holding only those reds with each NAMED.
      classified = nCells + nFiles + nCoords + nAnchors + nList + nACoords
      if (classified == 0 && nUnc == 0 && nPless == 0)
        die("CONTROL FAILED: the declared region carries no classified citation (cells=0 files=0 " \
            "coords=0 anchors=0 list=0 acoords=0); it asserts nothing this guard can check")

      # ── control: cells are cited, so a suite corpus must exist to resolve them against ──
      # Without this every cell reads as dangling and the count is an artefact of a missing tree.
      if (nCellQ > 0 && NNIX == 0)
        die("CONTROL FAILED: the region names test cell(s) but no suite corpus exists to resolve them")

      # One pass over the suite corpus, resolving every cited cell WHOLE and — where the citation
      # qualifies it — IN THE SUITE IT NAMES.
      #
      # ★ THE QUALIFIER IS A CLAIM, NOT DECORATION. `suite.cell` says the cell lives in THAT
      # suite, so resolving only the cell half made the suite half unfalsifiable: a citation that
      # named the wrong suite for a real cell read green, and the re-anchoring shape this construct
      # is built for — a row following a suite that moved — is exactly the drift that produces.
      #
      # ★ AND THE GATE FAILS OPEN ON A FILE THAT DECLARES NO SUITE THIS SCAN CAN SEE, which is the
      # one direction a recogniser over TEXT may take. A file whose suite name sits on a line of
      # its own (`tests = { s = {`) or which carries cells outside any `flake.tests` path is not a
      # file that CONTRADICTS the qualifier; it is a file the scan cannot speak about, and
      # refusing there would red a legitimate citation. Measured over the same 568-file corpus as
      # above — tracked `.nix` under `ci/` or `tests/`, across the 23 repositories that DECLARE a
      # region, and NOT the 709 over all 32 gen repositories, which is the population a figure here
      # drifts into — 12 of those files carry a `test-` LINE, the predicate the loop below applies,
      # that no declared suite path reaches; `gen-prelude/ci/tests/prelude.nix` holds 136 of them.
      for (i = 1; i <= NNIX && nCellQ > 0; i++) {
        p = ROOT "/" NIXF[i]
        nfl = 0
        while ((getline l < p) > 0) FL[++nfl] = l
        close(p)
        SUI = suitesof(FL, nfl)
        for (k = 1; k <= nfl; k++) {
          if (index(FL[k], "test-") == 0) continue
          for (j = 1; j <= nCellQ; j++) {
            if (CELLQ[j] in FOUND) continue
            if (!wholeword(FL[k], CELLNAME[CELLQ[j]])) continue
            FOUNDANY[CELLQ[j]] = 1
            cs = CELLSUITE[CELLQ[j]]
            if (cs == "" || SUI == "" || index(SUI, " " cs " ") > 0) FOUND[CELLQ[j]] = 1
          }
        }
      }
      # Two dispositions, because they are two repairs: a cell nothing defines is a dead citation,
      # and a cell its own suite does not define is a citation that followed the code only halfway.
      for (j = 1; j <= nCellQ; j++) {
        if (CELLQ[j] in FOUND) continue
        if (CELLQ[j] in FOUNDANY) badSuites[++nBadSu] = CELLQ[j]
        else badCells[++nBadCe] = CELLQ[j]
      }

      summary = "cells=" nCells+0 " files=" nFiles+0 " coords=" nCoords+0 " anchors=" nAnchors+0 \
                " list=" nList+0 " family=" nFamily+0 " prose=" nProse+0 " unclassified=" nUnc+0 \
                " acoords=" nACoords+0

      if (nBadCe + nBadSu + nBadF + nBadC + nBadAC + nBadA + nUnc + nBare == 0) {
        print "── " NAME "-agents-md-citations ──"
        print "region declared; " summary
        exit 0
      }

      print "region declared; " summary > "/dev/stderr"
      for (j = 1; j <= nUnc; j++)
        print "CITATION UNCLASSIFIED -- inside the region, names test- or .nix, matches no citation shape: " unc[j] > "/dev/stderr"
      if (nBadCe) print "CITATION DRIFT -- cells no suite defines: " join(badCells, nBadCe) > "/dev/stderr"
      if (nBadSu) print "CITATION DRIFT -- cells the cited suite does not define: " join(badSuites, nBadSu) > "/dev/stderr"
      if (nBadF)  print "CITATION DRIFT -- files that do not exist: " join(badFiles, nBadF) > "/dev/stderr"
      if (nBare) {
        print "CITATION UNBOUND -- bare or path-less coordinates state no content this check can verify: " join(bare, nBare) > "/dev/stderr"
        print "  cite path.nix:N:ident (a token the row is about, on line N) or path.nix:name (a binding)." > "/dev/stderr"
      }
      if (nBadC)  print "CITATION DRIFT -- coordinates that do not resolve: " join(badCoords, nBadC) > "/dev/stderr"
      if (nBadAC) print "CITATION DRIFT -- anchored coordinates that do not resolve: " join(badACoords, nBadAC) > "/dev/stderr"
      if (nBadA) {
        print "CITATION DRIFT -- binding anchors that do not resolve: " join(badAnchors, nBadA) > "/dev/stderr"
        print "  path.nix:name claims name is BOUND in path; a use site is cited as path.nix:N:name." > "/dev/stderr"
      }
      print "Repair: fix the citation so it resolves against this repository's tree, or take the" > "/dev/stderr"
      print "span out of the region by giving it its own ATX section -- a visible structural act." > "/dev/stderr"
      print "This check reads whether the evidence a claim offers still EXISTS, never whether the" > "/dev/stderr"
      print "claim is true; truth is carried by the Tests: anchor, which this refuses to let dangle." > "/dev/stderr"
      exit 1
    }
  '';
in
# Any other value is refused at EVALUATION, before any derivation exists: the direct route has no
# module type in front of it, so the builder states the admitted values itself.
if
  !builtins.elem sheet [
    "owed"
    "not-owed"
    "instructions"
  ]
then
  throw "agents-md-citations: `sheet` must be \"owed\", \"not-owed\" or \"instructions\"; got ${builtins.toJSON sheet}"
else
  pkgs.runCommand "${name}-agents-md-citations"
    {
      inherit root;
      sheetDeclared = sheet;
    }
    ''
      sheet="$root/AGENTS.md"

      # ── the domain: what the consumer DECLARED, read before the file is ──
      # A not-owed declaration is a positive subject, not an opt-out: the check reads it and refuses
      # when the tree contradicts it, so neither direction can be left silently.
      if [ "$sheetDeclared" = not-owed ]; then
        # -e follows a symlink and reports the TARGET, so a dangling link named AGENTS.md would read
        # as absent; it is still an entry in the tree, so -L is the second arm.
        if [ -e "$sheet" ] || [ -L "$sheet" ]; then
          echo "CONTROL FAILED: the consumer declares its AGENTS.md sheet not-owed, yet $sheet exists; the declaration and the tree contradict each other." >&2
          echo "Either delete the sheet, drop the not-owed declaration, or -- if the file is agent instructions and not a capability sheet -- declare it \"instructions\" (gen.ci.agentsMd.sheet for an mkCi consumer; the sheet argument for a direct consumer)." >&2
          exit 1
        fi
        echo "sheet declared not-owed and none is present; the check's subject here is that declaration, and it holds."
        touch $out
        exit 0
      fi

      # An instructions declaration names the file's ROLE: present, and not a sheet, so no region is
      # required and no citation is read. Absent or empty, the declaration names nothing and is
      # refused, the same contradiction as not-owed in the other direction.
      if [ "$sheetDeclared" = instructions ]; then
        if [ ! -s "$sheet" ]; then
          echo "CONTROL FAILED: the consumer declares its AGENTS.md an instructions file, yet no non-empty AGENTS.md is at $sheet; the declaration and the tree contradict each other." >&2
          echo "Either write the instructions file, or declare not-owed (gen.ci.agentsMd.sheet for an mkCi consumer; the sheet argument for a direct consumer)." >&2
          exit 1
        fi
        echo "AGENTS.md declared an instructions file and it is present; it is not a capability sheet, so no citation region is read."
        touch $out
        exit 0
      fi

      # ── positive control: the subject exists ──
      # Shape inherited from mdformat-plugins-check.nix: a guard whose subject was removed must say
      # so rather than pass. gen-harness takes this check over its OWN AGENTS.md, so the control has a
      # live subject in the repository that ships the gate and not only in its consumers. The remedy
      # names BOTH executable repairs; the removal sentence is scoped to a direct consumer, the only
      # one that can execute it -- an mkCi consumer has no handle on the check's wiring.
      if [ ! -s "$sheet" ]; then
        echo "CONTROL FAILED: no non-empty AGENTS.md at $sheet; this check has no subject." >&2
        echo "Either write the sheet, or -- if this repository owes none -- declare it: gen.ci.agentsMd.sheet = \"not-owed\" for an mkCi consumer, sheet = \"not-owed\" for a direct lib.checks.agentsMdCitations consumer." >&2
        echo "A direct consumer that deliberately removed its sheet may instead remove this check with it." >&2
        exit 1
      fi

      # The corpus is the SOURCE as the flake sees it, so it is exactly the tracked tree — no git in
      # the sandbox, and no untracked file can make a citation resolve that a fresh clone would red.
      ( cd "$root" && find . -type f | sed 's|^\./||' | sort ) > "$TMPDIR/files"
      grep -E '(^|/)(ci|tests)/' "$TMPDIR/files" | grep '\.nix$' > "$TMPDIR/nix" || true

      awk -v ROOT="$root" -v NAME="${name}" -v SHEET="$sheet" \
          -v FILELIST="$TMPDIR/files" -v NIXLIST="$TMPDIR/nix" \
          -v BINDER=${if anchorAtBinder then "1" else "0"} \
          -f ${classify} < /dev/null || exit 1

      touch $out
    ''

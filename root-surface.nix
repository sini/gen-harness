# Oracle for a library's PUBLISHED SURFACE AT ITS OWN DECLARED POINT (den-hoag-ydm94).
#
# WHY. A library that takes its substrate injected is a function f : Substrate -> Surface, and
# several roots publish f itself. A root `nix flake check` forces only f's WHNF, so a published
# member that throws — one namespace down or at the top — is green everywhere. This check applies
# the root at the point it declares and forces every name it publishes.
#
# ★ WHAT THE GREEN SAYS, AND NOTHING MORE. At this library's own declared point (`import <root> { }`,
# or the root itself when it is a set), every published name evaluates to WHNF. For a roster member
# the declared point is its root-lock pins, which is exactly what a standalone consumer receives. A
# root whose defaults are NOT root-lock pins is held at whatever those defaults are, and the green says only
# that: gen-vars' `lib ? null` point walks 19 of the 29 names its flake's `lib` publishes. It says
# nothing about the library applied at any other point; the hub's and the corpus's application (f at
# the hub's pins) is theirs to hold.
#
# ★ A PUBLISHED NAME IS A PATH THROUGH PLAIN NAMESPACES. A consumer addresses `lib.render.dot`, so
# that path is a published name at whatever depth it sits.
#   · A NAMESPACE is a plain attrset: not `_type`-tagged and not a derivation. One carrying
#     `__functor` without `_type` is descended into; its other attributes are addressable.
#   · A `_type`-TAGGED VALUE IS A LEAF. The tag declares the set is the representation of a value of
#     an abstract type (option types, `mkIf`, modules); its fields are the implementation, and they
#     are self-cyclic through `functor.type`, so descending would break the abstraction and not end.
#   · A DERIVATION IS A LEAF. Its attributes are its build interface; forcing into it instantiates.
#   · A FUNCTION IS A LEAF. The root is applied because the library declares s0 in its root lock; a
#     member function declares no point the library publishes as a namespace, so it is forced to WHNF
#     and its codomain is not walked. A member whose formals all default is an ordinary call, not a
#     namespace, and stays a leaf.
#   · Lists and scalars are values, forced to WHNF.
#
# ★ NO DEPTH BOUND (den-hoag-ydm94 Q0, arm U, defaulted-reversible; folded into sitting item R1).
# The only ceiling is the evaluator's call depth: a non-well-founded namespace (a plain cycle, or an
# infinitely generated one) reds LOUD with `max-call-depth exceeded`. Upstream and Determinate name
# the path in the trace through the error context below; Lix's default trace does not.
#
# ★ COST: ONE VISIT PER UNFOLDED NAME-PATH. Shared structure is not deduplicated, so a finite
# namespace DAG with sharing (`{ a = c; b = c; }` k levels deep) costs 2^k visits: measured at
# gen-bind, host, k = 16 / 20 / 22 => 1.4 / 3.2 / 8.6 s. No live consumer has that shape (every
# live walk <= 5.5 s upstream).
#
# ★ FOREIGN ROOTS ARE DECLARED. A namespace re-exported from another eval (ADR-0014: re-handing,
# not constructing — including a sibling library's re-handed namespace) is not this library's
# published surface: the re-export site is its own published name, what the name points at is not.
# `foreign.<path> = <origin>` names such a site; the walk forces the site to WHNF and stops
# without descending. A declaration the walk never stops at (an absent path, a leaf, or a path
# under another declared root) is refused by name, and any declaration beside `entry = "not-owed"`
# is refused by name, so a declaration is live exactly when the walk stops at it. The key is the
# path as the walk renders it, without the `lib.` prefix, with any segment that is not a plain
# identifier quoted as nixpkgs `showAttrPath` quotes it: an own name `"engine.lib"` and the nested
# path `engine.lib` are distinct keys, and the error context below names the key a declarer writes.
# ★ DECLARATION ONLY — THE LIMIT. ADR-0014 locates foreignness in eval provenance, which the author
# knows and no pure value-level predicate observes across all three evaluators:
#   · Declared own namespace: the check cannot verify that a declared path IS foreign, so a
#     declaration on an own namespace silences that namespace's walk; the origin text and the
#     unreached refusal are what an honest caller gets.
#   · Undeclared foreign root: walked as own. An undeclared divergent root aborts loudly with
#     `max-call-depth exceeded`, naming its path through the error context below (on Lix only under
#     `--show-trace`). An undeclared finite re-export is walked as own (passing green when its
#     names evaluate) and is the author's declaration debt.
let
  # s0: the root at its declared point. Arity dispatch because neither `import p` nor
  # `import p { }` is total over both root shapes (a set root, a lambda root).
  point =
    root:
    let
      f = import root;
    in
    if builtins.isFunction f then f { } else f;

  ns = v: builtins.isAttrs v && !(v ? _type) && (v.type or null) != "derivation";
  # nixpkgs `lib.strings.escapeNixIdentifier`, the segment rendering of `showAttrPath`.
  seg =
    n:
    if builtins.match "[a-zA-Z_][a-zA-Z0-9_'-]*" n != null then
      n
    else
      builtins.replaceStrings [ "$" ] [ "\\$" ] (builtins.toJSON n);
  render = p: n: if p == "" then seg n else "${p}.${seg n}";

in
{
  inherit point;

  check =
    {
      pkgs,
      name,
      # A SOURCE TREE, not a built package: `inputs.self.sourceInfo.outPath`, never `outPath`, which
      # under the `?dir=ci` layout is `<root>/ci`.
      root,
      entry ? "owed",
      foreign ? { },
    }:
    let
      hasRoot = builtins.pathExists (root + "/default.nix");
      green = pkgs.runCommand "${name}-root-surface" { } "touch $out";

      owed =
        let
          s = point root;
          # Returns the declared foreign roots it stopped at.
          walk =
            p: v:
            builtins.foldl' (
              acc: n:
              let
                x = v.${n};
                q = render p n;
              in
              builtins.addErrorContext "root-surface: while forcing the published name lib.${q}" (
                builtins.seq x (
                  if !(ns x) then
                    acc
                  else if foreign ? ${q} then
                    acc ++ [ q ]
                  else
                    acc ++ walk q x
                )
              )
            ) [ ] (builtins.attrNames v);
          stopped = walk "" s;
          unreached = builtins.filter (k: !(builtins.elem k stopped)) (builtins.attrNames foreign);
        in
        if unreached != [ ] then
          throw "root-surface: declared foreign but the walk never reached a namespace there: ${builtins.concatStringsSep ", " unreached}"
        else
          builtins.seq stopped green;
    in
    # Every arm below is a NAMED refusal: the direct route has no module type in front of it, and an
    # interpreter error ("path does not exist") names nothing a caller can act on.
    if entry != "owed" && entry != "not-owed" then
      throw "root-surface: `entry` must be \"owed\" or \"not-owed\"; got ${builtins.toJSON entry}"
    else if entry == "not-owed" then
      if hasRoot then
        throw "root-surface: declared not-owed but the root has a default.nix; drop the declaration, or remove the root entry"
      else if foreign != { } then
        throw "root-surface: declared not-owed but declares foreign roots (${builtins.concatStringsSep ", " (builtins.attrNames foreign)}); a not-owed root publishes no names"
      else
        pkgs.runCommand "${name}-root-surface" { }
          "echo 'root-surface declared not-owed and the root has no default.nix; the declaration is the subject, and it holds.'; touch $out"
    else if !hasRoot then
      throw "root-surface: owed (the default) but the root has no default.nix; declare gen.ci.rootSurface.entry = \"not-owed\" if this repository publishes no root entry"
    else
      owed;
}

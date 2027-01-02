# Pure test-inventory and target-selection helpers shared by `flake.testInventory` and `ci` CLI.
let
  hasPrefix = q: s: builtins.substring 0 (builtins.stringLength q) s == q;
  removePrefix =
    q: s:
    let
      ql = builtins.stringLength q;
    in
    if hasPrefix q s then builtins.substring ql (builtins.stringLength s - ql) s else s;
  countTests = s: builtins.length (builtins.filter (hasPrefix "test") (builtins.attrNames s));

  # Lazy per-plane inventory: reads attr names, optional open `meta`, and repo-relative
  # `unsafeGetAttrPos` (`null` when unavailable or outside `sourceRoot`). Never forces `expr`/`expected`.
  inventoryOf =
    {
      sourceRoot ? null,
      tests,
      testsError,
    }:
    let
      rootPrefix = if sourceRoot == null then null else "${sourceRoot}/";
      relFile =
        file:
        if file == null || rootPrefix == null then
          null
        else if hasPrefix rootPrefix file then
          removePrefix rootPrefix file
        else
          null;
      ofPlane = builtins.mapAttrs (
        _suite: subtests:
        builtins.mapAttrs (
          tn: t:
          let
            pos = builtins.unsafeGetAttrPos tn subtests;
          in
          {
            meta = t.meta or { };
            pos =
              if pos == null then
                null
              else
                let
                  file = relFile (pos.file or null);
                in
                if file == null then
                  null
                else
                  {
                    inherit file;
                    inherit (pos) line;
                  };
          }
        ) subtests
      );
    in
    {
      tests = ofPlane tests;
      testsError = ofPlane testsError;
    };

  # Resolve `<target>` against `inventory` (plane = "auto" | "tests" | "testsError"):
  # - exact suite key (`p ? target`) and exact `suite.cell` splits (`lib.hasPrefix "${sn}." target`)
  # - suite on both planes under "auto" -> `both-suites`
  # - cell on both planes -> `ambiguous-plane`
  # - multiple dotted splits in one plane -> `ambiguous-dot`
  # - 0 matches -> `missing`
  selectTarget =
    {
      inventory,
      plane ? "auto",
      target,
    }:
    let
      quote = builtins.toJSON;
      hitsIn =
        p:
        let
          suiteHits =
            if p ? ${target} && countTests p.${target} > 0 then
              [
                {
                  kind = "suite";
                  suite = target;
                  attr = quote target;
                }
              ]
            else
              [ ];
          cellHits = builtins.concatMap (
            sn:
            if hasPrefix "${sn}." target then
              let
                cn = builtins.substring (builtins.stringLength sn + 1) (builtins.stringLength target) target;
              in
              if (p.${sn} ? ${cn}) && hasPrefix "test" cn then
                [
                  {
                    kind = "cell";
                    suite = sn;
                    cell = cn;
                    attr = "${quote sn}.${quote cn}";
                  }
                ]
              else
                [ ]
            else
              [ ]
          ) (builtins.attrNames p);
        in
        suiteHits ++ cellHits;
      tv = if plane == "testsError" then [ ] else hitsIn inventory.tests;
      te = if plane == "tests" then [ ] else hitsIn inventory.testsError;
    in
    if builtins.length tv > 1 || builtins.length te > 1 then
      { status = "ambiguous-dot"; }
    else if tv == [ ] && te == [ ] then
      { status = "missing"; }
    else if tv != [ ] && te != [ ] then
      if (builtins.head tv).kind == "suite" && (builtins.head te).kind == "suite" then
        {
          status = "both-suites";
          vAttr = "tests." + (builtins.head tv).attr;
          ePath = [ (builtins.head te).suite ];
        }
      else
        { status = "ambiguous-plane"; }
    else if tv != [ ] then
      let
        h = builtins.head tv;
      in
      {
        status = "value";
        vAttr = (if h.kind == "suite" then "tests." else "testSingletons.") + h.attr;
      }
    else
      let
        h = builtins.head te;
      in
      {
        status = "error";
        eAttr = (if h.kind == "suite" then "testsError." else "testErrorSingletons.") + h.attr;
        ePath =
          if h.kind == "suite" then
            [ h.suite ]
          else
            [
              h.suite
              h.cell
            ];
      };
in
{
  inherit inventoryOf selectTarget;
}

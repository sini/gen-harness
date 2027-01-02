# Pure unit tests for `select-target.nix` (`inventoryOf` and `selectTarget`):
# - `inventoryOf` is lazy (never forces poisoned `expr`/`expected`), preserves open `meta`,
#   defaults absent `meta` to `{}`, and returns `null` for `pos.file` outside `sourceRoot`.
# - `selectTarget` handles single-plane suite/cell, `both-suites`, `ambiguous-plane`,
#   `ambiguous-dot` (dotted suite `a.test-b` + `test-c` vs `a` + `test-b.test-c`), and `missing`.
{ lib, ... }:
let
  st = import ../../select-target.nix { inherit lib; };
  sampleInv = st.inventoryOf {
    sourceRoot = "/repo/root";
    tests = {
      plain = {
        test-ok = {
          expr = 1;
          expected = 1;
          meta = {
            tags = [
              "deadbug"
              "issue-1"
            ];
            description = "ok cell";
          };
        };
      };
      shared = {
        test-v = {
          expr = 1;
          expected = 1;
        };
        test-both = {
          expr = 1;
          expected = 1;
        };
      };
      "a.test-b" = {
        test-c = {
          expr = 1;
          expected = 1;
        };
      };
      a = {
        "test-b.test-c" = {
          expr = 1;
          expected = 1;
        };
      };
    };
    testsError = {
      erronly = {
        test-poison = {
          expr = throw "POISON_EXPR";
          expectedError = {
            type = "ThrownError";
            msg = "POISON";
          };
        };
      };
      shared = {
        test-both = {
          expr = throw "e";
          expectedError = {
            type = "ThrownError";
            msg = "e";
          };
        };
      };
    };
  };
in
{
  flake.tests.selector-and-inventory = {
    test-inventory-does-not-force-poisoned-expr = {
      expr = sampleInv.testsError.erronly.test-poison.meta;
      expected = { };
    };

    test-inventory-preserves-open-meta = {
      expr = sampleInv.tests.plain.test-ok.meta;
      expected = {
        tags = [
          "deadbug"
          "issue-1"
        ];
        description = "ok cell";
      };
    };

    test-inventory-null-file-outside-source-root = {
      expr = sampleInv.tests.plain.test-ok.pos == null || sampleInv.tests.plain.test-ok.pos.file == null;
      expected = true;
    };

    test-select-value-suite-and-cell = {
      expr = {
        suite = st.selectTarget {
          inventory = sampleInv;
          target = "plain";
        };
        cell = st.selectTarget {
          inventory = sampleInv;
          target = "plain.test-ok";
        };
      };
      expected = {
        suite = {
          status = "value";
          vAttr = ''tests."plain"'';
        };
        cell = {
          status = "value";
          vAttr = ''testSingletons."plain"."test-ok"'';
        };
      };
    };

    test-select-error-only-cell = {
      expr = st.selectTarget {
        inventory = sampleInv;
        target = "erronly.test-poison";
      };
      expected = {
        status = "error";
        eAttr = ''testErrorSingletons."erronly"."test-poison"'';
        ePath = [
          "erronly"
          "test-poison"
        ];
      };
    };

    test-select-suite-on-both-planes = {
      expr = st.selectTarget {
        inventory = sampleInv;
        target = "shared";
      };
      expected = {
        status = "both-suites";
        vAttr = ''tests."shared"'';
        ePath = [ "shared" ];
      };
    };

    test-select-cell-on-both-planes-is-ambiguous = {
      expr =
        (st.selectTarget {
          inventory = sampleInv;
          target = "shared.test-both";
        }).status;
      expected = "ambiguous-plane";
    };

    test-select-dotted-split-is-ambiguous = {
      expr =
        (st.selectTarget {
          inventory = sampleInv;
          target = "a.test-b.test-c";
        }).status;
      expected = "ambiguous-dot";
    };

    test-select-missing-is-reported = {
      expr =
        (st.selectTarget {
          inventory = sampleInv;
          target = "nonexistent";
        }).status;
      expected = "missing";
    };
  };
}

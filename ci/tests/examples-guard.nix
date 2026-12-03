# The examples guard's generated cells (`../../examples-guard.nix`), each arm held at its verdict.
#
# A GREEN arm is the generated cell itself agreeing; a RED arm is the generated cell DISAGREEING, or
# its `expr` failing under `tryEval`, read here as a value so this suite stays green while showing
# the guard fires. `clean/` carries `examples/alpha`, `examples/beta` and a plain file the totality
# cell must not count; the fixture root itself carries no `examples/`.
{ inputs, lib, ... }:
let
  guard = import ../../examples-guard.nix { inherit lib; };
  fx = ./_fixtures/examples-guard;
  clean = fx + "/clean";

  holds = c: c.expr == c.expected;
  aborts = c: !(builtins.tryEval (builtins.deepSeq c.expr null)).success;
  suite =
    declared:
    guard.cells {
      root = clean;
      inherit declared;
    };

  bad = {
    expr = 1;
    expected = 2;
  };
  good = {
    expr = 1;
    expected = 1;
  };
in
{
  flake.tests.examples-guard = {
    test-a-complete-declaration-generates-cells-that-all-hold = {
      expr = lib.mapAttrs (_: holds) (suite {
        alpha.tests.test-good = good;
        beta.out = 1;
      });
      expected = {
        test-every-example-directory-is-declared = true;
        test-alpha-forces-under-deepSeq = true;
        test-alpha-every-leaf-holds = true;
        test-beta-forces-under-deepSeq = true;
        test-beta-every-leaf-holds = true;
      };
    };

    test-an-undeclared-directory-reds-totality = {
      expr = (suite { alpha = { }; }).test-every-example-directory-is-declared;
      expected = {
        expr = [
          "alpha"
          "beta"
        ];
        expected = [ "alpha" ];
      };
    };

    test-a-declaration-with-no-directory-reds-totality = {
      expr =
        (guard.cells {
          root = fx;
          declared.alpha = { };
        }).test-every-example-directory-is-declared;
      expected = {
        expr = [ ];
        expected = [ "alpha" ];
      };
    };

    test-control-a-declared-empty-set-over-examples-reds-totality = {
      expr = (suite { }).test-every-example-directory-is-declared;
      expected = {
        expr = [
          "alpha"
          "beta"
        ];
        expected = [ ];
      };
    };

    # THE DEFAULT IS THE GUARD. Every other cell here hands `guard.cells` an explicit `declared`;
    # this one applies `mkCi` to a consumer over `clean/` with NO `gen.ci.examples` definition, so it
    # reads the option's default through the module. The consumer is undeclared, and its totality
    # cell is present and red.
    test-an-undeclared-consumer-over-examples-reds-totality = {
      expr =
        (inputs.gen-harness.lib.mkCi {
          inputs = {
            inherit (inputs) nixpkgs gen-harness;
            self = {
              outPath = clean;
              sourceInfo.outPath = clean;
            };
          };
          name = "fixture";
          testModules = ./_fixtures/plane/none;
          extraModules = [ { gen.ci.rootSurface.entry = "not-owed"; } ];
        }).tests.gen-ci-examples.test-every-example-directory-is-declared or null;
      expected = {
        expr = [
          "alpha"
          "beta"
        ];
        expected = [ ];
      };
    };

    test-no-examples-and-no-declaration-is-no-suite = {
      expr = guard.cells {
        root = fx;
        declared = { };
      };
      expected = { };
    };

    # The force reaches a nested throw; the control shows `seq` does not, so the cell is not
    # asserting on the spine.
    test-a-value-that-throws-reds-force = {
      expr = aborts (suite { alpha.out.inner = throw "seeded"; }).test-alpha-forces-under-deepSeq;
      expected = true;
    };
    test-control-seq-passes-the-same-value = {
      expr = (builtins.tryEval (builtins.seq { out.inner = throw "seeded"; } true)).success;
      expected = true;
    };

    # A disagreeing leaf is a value, so `deepSeq` passes it; only the leaves cell names it.
    test-a-disagreeing-leaf-passes-force-and-reds-leaves = {
      expr =
        let
          s = suite {
            alpha.tests = {
              test-bad = bad;
              test-good = good;
            };
          };
        in
        {
          force = holds s.test-alpha-forces-under-deepSeq;
          leaves = s.test-alpha-every-leaf-holds.expr;
        };
      expected = {
        force = true;
        leaves = [ "tests.test-bad" ];
      };
    };

    # An `expectedError` leaf is a correct example whose `expr` throws: neither cell fails it.
    test-an-expectedError-leaf-that-throws-holds = {
      expr = lib.mapAttrs (_: holds) (suite {
        alpha.tests.test-throws = {
          expr = throw "an example's documented error";
          expectedError.type = "ThrownError";
        };
        beta = { };
      });
      expected = {
        test-every-example-directory-is-declared = true;
        test-alpha-forces-under-deepSeq = true;
        test-alpha-every-leaf-holds = true;
        test-beta-forces-under-deepSeq = true;
        test-beta-every-leaf-holds = true;
      };
    };

    test-an-expectedError-leaf-that-does-not-throw-reds-leaves = {
      expr =
        (suite {
          alpha.tests.test-no-throw = {
            expr = 1;
            expectedError.type = "ThrownError";
          };
        }).test-alpha-every-leaf-holds.expr;
      expected = [ "tests.test-no-throw" ];
    };

    # An exclusion is counted by totality, skipped by force and leaves, and listed by a cell whose
    # name carries its row. The control is the same exclusion with its directory undeclared.
    test-an-excluded-directory-is-skipped-and-listed-with-its-row = {
      expr = lib.mapAttrs (_: holds) (
        guard.cells {
          root = clean;
          declared.alpha = { };
          excluded.beta = {
            row = "den-hoag-tyu25";
            reason = "its closure contains the member";
          };
        }
      );
      expected = {
        test-every-example-directory-is-declared = true;
        test-alpha-forces-under-deepSeq = true;
        test-alpha-every-leaf-holds = true;
        test-beta-excluded-citing-den-hoag-tyu25 = true;
      };
    };
    test-control-without-the-exclusion-the-directory-reds-totality = {
      expr = holds (suite { alpha = { }; }).test-every-example-directory-is-declared;
      expected = false;
    };

    test-an-exclusion-with-no-row-is-refused = {
      expr =
        (guard.cells {
          root = clean;
          declared.alpha = { };
          excluded.beta.reason = "its closure contains the member";
        }).test-beta-excluded-citing-no-row.expr;
      expected = [ "names no tracking row" ];
    };

    test-an-exclusion-naming-a-missing-directory-is-refused = {
      expr =
        (guard.cells {
          root = clean;
          declared = {
            alpha = { };
            beta = { };
          };
          excluded.gamma = {
            row = "den-hoag-tyu25";
            reason = "stale";
          };
        }).test-gamma-excluded-citing-den-hoag-tyu25.expr;
      expected = [ "examples/gamma is not a directory on disk" ];
    };

    test-an-exclusion-duplicating-a-declaration-is-refused = {
      expr =
        let
          s = guard.cells {
            root = clean;
            declared = {
              alpha = { };
              beta = { };
            };
            excluded.beta = {
              row = "den-hoag-tyu25";
              reason = "both";
            };
          };
        in
        {
          cell = s.test-beta-excluded-citing-den-hoag-tyu25.expr;
          totality = holds s.test-every-example-directory-is-declared;
        };
      expected = {
        cell = [ "is also declared in gen.ci.examples" ];
        totality = false;
      };
    };

    # An exclusion is counted by totality beside an empty declaration.
    test-an-exclusion-alone-arms-totality = {
      expr =
        (guard.cells {
          root = clean;
          declared = { };
          excluded.beta = {
            row = "den-hoag-tyu25";
            reason = "r";
          };
        }).test-every-example-directory-is-declared;
      expected = {
        expr = [
          "alpha"
          "beta"
        ];
        expected = [ "beta" ];
      };
    };

    # ── INTEGRATION EXAMPLES (`exampleAtOwnLock`) ──
    # `integration/` carries `examples/alpha` and the anchored `.gitignore` line, and no lock. The
    # suite holds the class in one cell and forces nothing: the value is forced at the relock.
    test-an-integration-declaration-gets-the-not-committed-cell-only = {
      expr = lib.mapAttrs (_: holds) (
        guard.cells {
          root = fx + "/integration";
          declared.alpha = guard.exampleAtOwnLock "alpha" (_: throw "forced at the relock, never here");
        }
      );
      expected = {
        test-every-example-directory-is-declared = true;
        test-alpha-integration-lock-is-not-committed = true;
      };
    };

    # Without the `.gitignore` line the relock does not classify the example, so nothing would force
    # it; the cell refuses instead. `clean/` has no `.gitignore`.
    test-an-integration-declaration-without-the-gitignore-line-is-refused = {
      expr =
        (guard.cells {
          root = clean;
          declared = {
            alpha = guard.exampleAtOwnLock "alpha" (f: f);
            beta = { };
          };
        }).test-alpha-integration-lock-is-not-committed.expr;
      expected = [ "the root .gitignore lacks the exact line /examples/alpha/flake.lock" ];
    };

    test-a-committed-integration-lock-is-refused = {
      expr =
        builtins.elem "examples/demo/flake.lock is committed"
          (guard.cells {
            root = ./_fixtures/example-graft;
            declared = {
              demo = guard.exampleAtOwnLock "demo" (f: f);
              pathy = { };
            };
          }).test-demo-integration-lock-is-not-committed.expr;
      expected = true;
    };

    test-an-integration-declaration-naming-another-directory-is-refused = {
      expr =
        (guard.cells {
          root = fx + "/integration";
          declared.alpha = guard.exampleAtOwnLock "beta" (f: f);
        }).test-alpha-integration-lock-is-not-committed.expr;
      expected = [ "declared as alpha but grafts examples/beta" ];
    };

    # The relock's cells: keyed by directory, the force and leaves cells over `select (flakeOf dir)`,
    # and nothing for a library declaration.
    test-the-relock-cells-are-keyed-by-integration-directory = {
      expr =
        let
          r = guard.relockCells {
            declared = {
              alpha = guard.exampleAtOwnLock "alpha" (f: f.tests);
              beta = { };
            };
            flakeOf = dir: {
              tests.test-dir = {
                expr = dir;
                expected = "alpha";
              };
            };
          };
        in
        lib.mapAttrs (_: lib.mapAttrs (_: holds)) r;
      expected.alpha = {
        test-alpha-forces-under-deepSeq = true;
        test-alpha-every-leaf-holds = true;
      };
    };
    test-a-red-integration-value-reds-its-relock-cell = {
      expr =
        (guard.relockCells {
          declared.alpha = guard.exampleAtOwnLock "alpha" (f: f);
          flakeOf = _: { tests.test-bad = bad; };
        }).alpha.test-alpha-every-leaf-holds.expr;
      expected = [ "tests.test-bad" ];
    };

    # `mkCi` adds `examples/` to the read roots exactly when the source carries it.
    test-the-read-root-is-added-only-where-examples-exists = {
      expr = {
        present = map toString (guard.readRoot "examples" clean);
        absent = guard.readRoot "examples" fx;
      };
      expected = {
        present = [ "${toString clean}/examples" ];
        absent = [ ];
      };
    };

    # The JOIN itself, read through `mkCi`: the domain the guard is handed (`readRootsDeclared`)
    # over a source carrying `lib/` and no `examples/`, and over `clean/`, which carries
    # `examples/` and no `lib/`. Deleting either join from `mkCi.nix` reds this cell; the
    # function cell above would stay green.
    test-mkCi-joins-lib-and-examples-only-where-the-source-carries-them =
      let
        testModules = ./_fixtures/plane/none;
        declared =
          src:
          map toString
            (inputs.gen-harness.lib.mkCi {
              inputs = {
                inherit (inputs) nixpkgs gen-harness;
                self = {
                  outPath = src;
                  sourceInfo.outPath = src;
                };
              };
              name = "fixture";
              inherit testModules;
              extraModules = [
                { gen.ci.rootSurface.entry = "not-owed"; }
                ({ readRootsDeclared, ... }: { flake.readRootsProbe = readRootsDeclared; })
              ];
            }).readRootsProbe;
        withLib = fx + "/lib-only";
      in
      {
        expr = {
          present = declared withLib;
          absent = declared clean;
        };
        expected = {
          present = map toString [
            testModules
            (withLib + "/lib")
          ];
          absent = map toString [
            testModules
            (clean + "/examples")
          ];
        };
      };
  };
}

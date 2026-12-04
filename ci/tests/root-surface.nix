# `checks.root-surface`'s GREEN arms, through the published builder `lib.checks.rootSurface`.
#
# The builder's green value is `pkgs.runCommand`'s, so `pkgs` is a stub returning the derivation's
# NAME: the verdict is decided at evaluation, before anything is built, and that is the unit held
# here. The refusal arms abort, so they live on `ci/tests-error.nix`, each pinned to its message.
{ inputs, ... }:
let
  pkgs.runCommand =
    n: _: _:
    n;
  check =
    args:
    inputs.gen-harness.lib.checks.rootSurface (
      {
        inherit pkgs;
        name = "fx";
      }
      // args
    );
  fx = ./_fixtures/root-surface;
in
{
  flake.tests.root-surface = {
    # A SET root is the surface itself; calling it (`import p { }`) would abort.
    test-a-set-root-is-walked-without-being-called = {
      expr = check { root = fx + "/set-root"; };
      expected = "fx-root-surface";
    };

    # Every leaf class carries a throwing field that is not a published name: green only if the
    # walk stops at a `_type`-tagged value, a derivation and a list's elements.
    test-a-lambda-root-stops-at-typed-derivation-and-list-leaves = {
      expr = check { root = fx + "/lambda-root"; };
      expected = "fx-root-surface";
    };

    # LIVE CONTROL for the cell above: the same builder over a root whose throw sits two plain
    # namespaces down refuses. Without it the cell above is satisfied by a walk that descends nowhere.
    test-control-a-plain-namespace-is-descended-into = {
      expr =
        (builtins.tryEval (
          inputs.gen-harness.lib.checks.rootSurface {
            inherit pkgs;
            name = "fx";
            root = fx + "/nested-throw";
          }
        )).success;
      expected = false;
    };

    test-a-declared-foreign-root-stops-the-walk = {
      expr = check {
        root = fx + "/foreign-root";
        foreign."engine.lib" = "a self-referential fixture namespace";
      };
      expected = "fx-root-surface";
    };

    # LIVE CONTROL for the cell above: the same root undeclared refuses, because the walk forces
    # `bad`. Without it the cell above is satisfied by a walk that descends nowhere.
    test-control-an-undeclared-foreign-root-is-walked = {
      expr =
        (builtins.tryEval (
          inputs.gen-harness.lib.checks.rootSurface {
            inherit pkgs;
            name = "fx";
            root = fx + "/foreign-root";
          }
        )).success;
      expected = false;
    };

    # The own name `"engine.lib"` is declared by its quoted key; the nested `engine.lib` is walked.
    # Its pair on the error plane declares the nested path and reds on the own name's throw.
    test-a-quoted-key-declares-the-own-dotted-name = {
      expr = check {
        root = fx + "/dotted-name";
        foreign."\"engine.lib\"" = "a fixture own name";
      };
      expected = "fx-root-surface";
    };

    # A tombstone is no published shape (den-hoag-ufv7b): the builder takes no `retired` declaration,
    # and the module publishes no generated message cells.
    test-the-builder-declares-no-tombstones = {
      expr = {
        retired = builtins.functionArgs inputs.gen-harness.lib.checks.rootSurface ? retired;
        retiredCells = import ../../root-surface.nix ? retiredCells;
        foreign = builtins.functionArgs inputs.gen-harness.lib.checks.rootSurface ? foreign;
      };
      expected = {
        retired = false;
        retiredCells = false;
        foreign = true;
      };
    };

    test-not-owed-holds-at-a-root-with-no-default-nix = {
      expr = check {
        root = fx;
        entry = "not-owed";
      };
      expected = "fx-root-surface";
    };
  };
}

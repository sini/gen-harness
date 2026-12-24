# The README test-count check's arming (`../../readme-test-counts.nix`), one cell per arm.
#
# WHY HERE. The check exists only for a README carrying the marker outside code, and this
# repository's README quotes it only inside code, so `checks.readme-test-counts` is never built on
# the harness itself. Without these cells a regression in the judge would land green here and
# surface first as a red in every marked member after its relock. Each cell holds the claims its
# arm's seed must be read as and the failures they must produce, so a pattern that stops matching
# reds the arm by name. Reading the arms from the module rather than restating them keeps one
# statement of each seed; editing a seed's expectation to match a broken judge is the move this
# suite exists to refuse.
{ lib, ... }:
let
  rtc = import ../../readme-test-counts.nix { inherit lib; };
in
{
  flake.tests.readme-test-counts =
    lib.mapAttrs' (
      k: a:
      lib.nameValuePair "test-arm-${k}" {
        expr = rtc.armState.${k};
        expected = {
          inherit (a) claims failures;
        };
      }
    ) rtc.arms
    // {
      # The census, by exact count: an arm deleted from the module takes its cell with it, and only
      # this figure sees the deletion.
      test-the-arm-set-holds-its-census = {
        expr = builtins.length (builtins.attrNames rtc.arms);
        expected = 14;
      };
    };
}

#!/usr/bin/env bash
# THE EVALUATOR-PIN FRESHNESS READER. Each evaluator `evaluators.yml` pins is read against that
# evaluator's LATEST release (owner ruling 2026-09-24, "latest pins", den-hoag-lbtnv): a pin behind
# it is STALE and owed a bump through a relock.
#
# FRESHNESS IS NOT ACCEPTANCE (den-hoag-pnegn). "Latest" is a fact about the network at the moment
# of reading, so it moves on unchanged inputs; this reader therefore reports and never gates a
# landing. Acceptance, exact and gating, is `evaluator identity` in every column of
# `evaluators.yml` (the running binary is its pin and its error-plane engine) and
# `ci/tests/engine-pins.nix` (each pin is its engine input's version). It runs as a workflow job of
# gen-harness's own CI, not a flake check, because a pure check has no network.
#
# Sources of "latest", one per evaluator:
#   upstream     https://nixos.org/nix/install redirects to releases.nixos.org/nix/nix-<v>/install
#   Determinate  https://github.com/DeterminateSystems/nix-installer/releases/latest redirects to …/tag/v<v>
#   Lix          https://releases.lix.systems/manifest.nix names …-lix-<v> per system
# LATEST_NIX, LATEST_DETERMINATE and LATEST_LIX, when set, replace a source (the reader's arms); set
# and empty reads as could-not-measure.
#
# EXIT: 0 CURRENT, every pin is latest · 1 STALE, a pin differs from latest (named) · 2 UNKNOWN,
# could not measure — a source unreachable or unparseable, or a pin unreadable. A failed read is
# never reported as current.
set -uo pipefail
wf=${1:-.github/workflows/evaluators.yml}

pin() {
  sed -n "s/^  $1: \"\([^\"]*\)\".*/\1/p" "$wf"
}
redirect() {
  curl -sSfI --max-time 30 "$1" | tr -d '\r' | sed -n 's/^[Ll]ocation: //p' | tail -n1
}

latest_nix=${LATEST_NIX-$(redirect https://nixos.org/nix/install | sed -n 's|.*/nix-\([0-9][0-9.]*\)/install$|\1|p')}
latest_det=${LATEST_DETERMINATE-$(redirect https://github.com/DeterminateSystems/nix-installer/releases/latest | sed -n 's|.*/tag/v\([0-9][0-9.]*\)$|\1|p')}
latest_lix=${LATEST_LIX-$(curl -sSf --max-time 30 https://releases.lix.systems/manifest.nix | sed -n 's|.*x86_64-linux = "/nix/store/[a-z0-9]*-lix-\([0-9][0-9.]*\)";.*|\1|p')}

st=0
for row in "NIX_VERSION upstream $latest_nix" "DETERMINATE_VERSION Determinate $latest_det" "LIX_VERSION Lix $latest_lix"; do
  read -r key label latest <<<"$row"
  have=$(pin "$key")
  if [ -z "$have" ] || [ -z "$latest" ]; then
    echo "FRESHNESS UNKNOWN: $label: pin '${have}' from $wf, latest '${latest}' — could not measure"
    st=2
  elif [ "$have" != "$latest" ]; then
    echo "FRESHNESS STALE: upstream ahead: $label $latest > pinned $have — bump $key in $wf through a relock"
    [ "$st" -eq 2 ] || st=1
  else
    echo "FRESHNESS CURRENT: $label $have"
  fi
done
exit "$st"

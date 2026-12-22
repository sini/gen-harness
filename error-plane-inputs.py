# Points `checks.tests-error`'s written lock at the build-dir copies of its re-pinned inputs, then
# refuses any `path` node still naming the outer store (`error-plane-check.nix`, THE INPUT COPY).
#
#   error-plane-inputs.py LOCK REPINNED_JSON INDIR STOREDIR
#
# REPINNED_JSON maps each re-pinned node to its store tree; the builder has copied every tree to
# INDIR/<basename>. The REFUSAL is a second pass over the file as written back, and it reads every
# node, not REPINNED_JSON's keys: a node re-pinned without its path rewritten (an edit to either
# half) is green and only slow, so nothing else would see it.
#
# EXIT: 0 every `path` node is off STOREDIR · 1 refused, the nodes named.
import json
import os
import sys


def rewrite(lock_file, repinned, indir):
    with open(lock_file) as f:
        lock = json.load(f)
    for n, p in repinned.items():
        lock["nodes"][n]["locked"]["path"] = os.path.join(indir, os.path.basename(p))
    with open(lock_file, "w") as f:
        json.dump(lock, f)


def outside(lock_file, storedir):
    with open(lock_file) as f:
        nodes = json.load(f)["nodes"]
    prefix = storedir.rstrip("/") + "/"
    return sorted(
        n for n, node in nodes.items()
        if node.get("locked", {}).get("type") == "path"
        and os.path.normpath(node["locked"].get("path", "")).startswith(prefix)
    )


def main():
    lock_file, repinned_file, indir, storedir = sys.argv[1:5]
    with open(repinned_file) as f:
        repinned = json.load(f)
    rewrite(lock_file, repinned, indir)
    bad = outside(lock_file, storedir)
    if bad:
        print(
            "error plane: REFUSED: " + ", ".join(f"`{n}`" for n in bad)
            + f" still read{'s' if len(bad) == 1 else ''} a `path` input under {storedir}, not its copy under {indir}:"
            " every cell would re-walk the store tree (den-hoag-e7oa1)",
            file=sys.stderr,
        )
        return 1
    print(f"error plane: {len(repinned)} re-pinned nodes read {len(set(repinned.values()))} input trees under {indir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

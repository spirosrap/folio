#!/bin/sh
# Brings Folio itself (server.py, index.html, icon.svg) into Upstream/, unchanged, from its own repository,
# and writes down in Upstream/SOURCE which commit they are. Run it when Folio has a new version:
#
#   sh Scripts/sync_folio.sh [path/to/folio]   from a checkout (default ../folio), or the newest from GitHub when there is none
#   sh Scripts/sync_folio.sh --check           only confirm that Upstream/ still is what Upstream/SOURCE says
#
# Nothing in Upstream/ is edited here: the Mac app runs the same files as the Linux version.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
up="$root/Upstream"
files="server.py index.html icon.svg"
repo=https://github.com/spirosrap/folio

sum() {
    if command -v shasum >/dev/null 2>&1; then s=$(shasum -a 256 "$1"); else s=$(sha256sum "$1"); fi
    echo "${s%% *}"
}

if [ "${1:-}" = "--check" ]; then
    [ -f "$up/SOURCE" ] || { echo "Upstream/SOURCE is missing" >&2; exit 1; }
    for f in $files; do
        want=$(sed -n "s/^sha256 \([0-9a-f]*\)  $f\$/\1/p" "$up/SOURCE")
        if [ -z "$want" ] || [ "$(sum "$up/$f")" != "$want" ]; then
            echo "Upstream/$f is not the file Upstream/SOURCE names. Folio's own files are changed in $repo, then brought here with Scripts/sync_folio.sh." >&2
            exit 1
        fi
    done
    exit 0
fi

src=${1:-"$root/../folio"}
tmp=
if [ ! -f "$src/server.py" ]; then
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    git clone --quiet --depth 1 "$repo" "$tmp/folio"
    src="$tmp/folio"
fi
if ! git -C "$src" diff --quiet HEAD -- $files; then
    echo "$src has changes to Folio's files that are not committed; commit them there first." >&2
    exit 1
fi

for f in $files; do cp "$src/$f" "$up/$f"; done
{
    echo "repository $repo"
    echo "commit $(git -C "$src" rev-parse HEAD)"
    echo "version $(sed -n 's/^VERSION = "\(.*\)"$/\1/p' "$up/server.py" | head -n 1)"
    for f in $files; do echo "sha256 $(sum "$up/$f")  $f"; done
} > "$up/SOURCE"
cat "$up/SOURCE"

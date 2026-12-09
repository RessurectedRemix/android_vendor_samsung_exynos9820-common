#!/usr/bin/env bash
# Rebuild the pinned Mesa 27 candidate without installing vendor binaries.
set -euo pipefail
RECIPE_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
export ROM=${ROM:-$(realpath "$RECIPE_DIR/../../../..")}
export SOURCE_DIR=${SOURCE_DIR:-$HOME/panfrost-mesa27-package.Y3QZYjJV/sources}
if [[ ${1:-} == --check ]]; then
    (cd "$RECIPE_DIR/build"; sha256sum --strict -c SHA256SUMS)
    (cd "$SOURCE_DIR"; sha256sum --strict -c "$RECIPE_DIR/build/SOURCE_SHA256SUMS")
    (cd "$RECIPE_DIR"; sha256sum --strict -c binaries.sha256)
    for script in "$RECIPE_DIR"/build/*.sh; do bash -n "$script"; done
    echo 'Pinned Mesa 27 sources, recipe and vendor binaries verified'
elif [[ $# == 0 ]]; then
    exec bash "$RECIPE_DIR/build/run-build.sh"
else
    echo "Usage: $0 [--check]" >&2
    exit 2
fi

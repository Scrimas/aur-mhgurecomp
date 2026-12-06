#!/bin/bash
# The Arch side of publish.sh: brings each <package> to <version> when that is newer, and rewrites its .SRCINFO (also
# after a hand edit to the PKGBUILD, so it never lags behind). Needs makepkg and pacman-contrib, as a normal user.
# Usage: bump.sh <package> <version> [<package> <version> ...]
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
while [ $# -ge 2 ]; do
    pkg=$1 tag=$2
    shift 2
    # never backwards: a release later turned into a pre-release (0.21.0) stays until a newer one passes it
    if [ "$(vercmp "$tag" "$(sed -n 's/^pkgver=//p' "$pkg/PKGBUILD")")" -gt 0 ]; then
        sed -i "s/^pkgver=.*/pkgver=$tag/; s/^pkgrel=.*/pkgrel=1/" "$pkg/PKGBUILD"
        (cd "$pkg" && updpkgsums)
    fi
    (cd "$pkg" && makepkg --printsrcinfo > .SRCINFO)
done

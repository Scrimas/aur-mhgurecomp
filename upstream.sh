#!/bin/bash
# Prints the MHGURecomp version a package follows. Needs only curl and jq.
#   mhgurecomp-bin             the latest full release, as upstream's own updater
#   mhgurecomp-prerelease-bin  the newest build, pre-releases included
set -euo pipefail
api=https://api.github.com/repos/morerokk/MHGURecomp/releases
auth=()
# runners share addresses: without a token, GitHub's 60 requests an hour per address can run out
[ -n "${GH_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GH_TOKEN")
case ${1:-} in
    mhgurecomp-bin) tag=$(curl -fsS --retry 3 "${auth[@]}" "$api/latest" | jq -r .tag_name) ;;
    mhgurecomp-prerelease-bin) tag=$(curl -fsS --retry 3 "${auth[@]}" "$api?per_page=1" | jq -r '.[0].tag_name') ;;
    *) echo "usage: $0 mhgurecomp-bin | mhgurecomp-prerelease-bin" >&2; exit 1 ;;
esac
# pkgver may not hold '-', ':', '/' or spaces: a tag outside this needs the PKGBUILD looked at
[[ $tag =~ ^[0-9][0-9A-Za-z.]*$ ]] || { echo "unexpected release tag '$tag': not packaged" >&2; exit 1; }
echo "$tag"

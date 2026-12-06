#!/bin/bash
# One attempt of the bot. When the AUR is behind upstream, or always for a push, a manual run or a retry: brings each
# package to the MHGURecomp version it follows, commits that here, then pushes every package whose files differ from
# its AUR repo. Any error makes it exit non-zero, for backoff.sh to count.
# Usage: publish.sh schedule | retry | <other GitHub event name>, with the AUR key in AUR_SSH_KEY. Only "schedule"
# stops at the version check: a retry redoes everything, as the failed attempt may have been a hand edit at the same
# version (a new pkgrel, a fix) that a version check can't see.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
pkgs=(mhgurecomp-bin mhgurecomp-prerelease-bin)
# the AUR shows commit authors publicly: a name, no address
git() { command git -c user.name=Scrimas -c user.email= "$@"; }
field() { sed -n "s/^$1=//p" "$2/PKGBUILD"; }

declare -A tag
for pkg in "${pkgs[@]}"; do tag[$pkg]=$(./upstream.sh "$pkg"); done

if [ "${1:-}" = schedule ]; then
    aur=$(curl -fsS --retry 3 'https://aur.archlinux.org/rpc/v5/info?arg[]=mhgurecomp-bin&arg[]=mhgurecomp-prerelease-bin')
    behind=
    for pkg in "${pkgs[@]}"; do
        have=$(jq -r --arg p "$pkg" '.results[] | select(.Name == $p) | .Version | split("-")[0]' <<< "$aur")
        # behind only when upstream is newer: a release turned into a pre-release must not start a run every time
        [ "$(printf '%s\n' "${tag[$pkg]}" "$have" | sort -V | tail -n1)" = "$have" ] || behind=1
    done
    [ -n "$behind" ] || exit 0
fi

args=()
for pkg in "${pkgs[@]}"; do args+=("$pkg" "${tag[$pkg]}"); done
if command -v makepkg > /dev/null; then
    ./bump.sh "${args[@]}"
else
    # makepkg runs on Arch as a normal user: a throwaway Arch container, as this user's id so the files stay theirs
    docker run --rm -v "$PWD:/repo" -w /repo -e HOST_UID="$(id -u)" archlinux:base-devel bash -euc '
        pacman -Syu --noconfirm --needed pacman-contrib > /dev/null
        useradd -m -u "$HOST_UID" builder
        runuser -u builder -- ./bump.sh "$@"' _ "${args[@]}"
fi
for pkg in "${pkgs[@]}"; do
    git add "$pkg/PKGBUILD" "$pkg/.SRCINFO"
    git diff --cached --quiet || git commit -q -m "$pkg: $(field pkgver "$pkg")-$(field pkgrel "$pkg")"
done
git push -q origin HEAD

# a folder of its own, so a run on someone's machine leaves their ~/.ssh alone
ssh_dir=$(mktemp -d)
(umask 077 && printf '%s\n' "$AUR_SSH_KEY" > "$ssh_dir/key")
# the AUR's published ed25519 host key, SHA256:RFzBCUItH9LZS0cKB5UE6ceAYhBD5C8GeOBip8Z11+4
echo 'aur.archlinux.org ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEuBKrPzbawxA/k2g6NcyV5jmqwJ2s+zpgZGZ7tpLIcN' \
    > "$ssh_dir/known_hosts"
export GIT_SSH_COMMAND="ssh -i $ssh_dir/key -o IdentitiesOnly=yes -o UserKnownHostsFile=$ssh_dir/known_hosts"

for pkg in "${pkgs[@]}"; do
    aur=$(mktemp -d)
    git clone -q "ssh://aur@aur.archlinux.org/$pkg.git" "$aur"
    # the package folder's tracked files replace the AUR repo's, so a file removed here goes there too
    git -C "$aur" rm -q -r --ignore-unmatch .
    git ls-files -z "$pkg" | xargs -0 cp -t "$aur"
    git -C "$aur" add -A
    if git -C "$aur" diff --cached --quiet; then echo "$pkg: the AUR is up to date"; continue; fi
    # the AUR commit says what the last commit here touching this package said
    git -C "$aur" commit -q -m "$(git log -1 --format=%B -- "$pkg")"
    git -C "$aur" push -q origin HEAD:master
    echo "$pkg: published $(field pkgver "$pkg")-$(field pkgrel "$pkg")"
done

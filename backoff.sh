#!/bin/bash
# The bot's retry state after failures: a one-commit branch "backoff" whose message is the number of failures in a
# row, dated at the last one. No branch: the last attempt worked.
#   backoff.sh due     for a scheduled run: "go" with no failure, "retry" once the wait after the last failure is over
#                      (15 min, 1 h and 3 h after failures 1, 2 and 3; after the 4th never: only a manual run), else
#                      "wait"
#   backoff.sh failed  counts one more failure; the 4th in a row turns the workflow off and exits 1, so GitHub sends
#                      its one failure email (the retries before it fail quietly)
#   backoff.sh ok      clears the count
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
waits=(0 900 3600 10800)
git() { command git -c user.name=Scrimas -c user.email= "$@"; }

state() {  # prints "<failures> <time of the last one>"
    local rc=0
    git ls-remote -q --exit-code origin refs/heads/backoff > /dev/null || rc=$?
    if [ "$rc" = 2 ]; then echo '0 0'; return; fi
    [ "$rc" = 0 ]  # anything else: GitHub's git unreachable
    git fetch -q origin backoff
    git log -1 --format='%s %ct' FETCH_HEAD
}
s=$(state)
read -r n last <<< "$s"

case ${1:-} in
    due)
        if [ "$n" -ge ${#waits[@]} ] || [ $(($(date +%s) - last)) -lt "${waits[n]}" ]; then echo wait
        elif [ "$n" = 0 ]; then echo go
        else echo retry; fi ;;
    ok)
        [ "$n" = 0 ] || git push -q origin :refs/heads/backoff ;;
    failed)
        n=$((n + 1))
        git push -qf origin "$(git commit-tree "$(git hash-object -w -t tree /dev/null)" -m "$n"):refs/heads/backoff"
        [ "$n" -ge ${#waits[@]} ] || exit 0
        gh workflow disable publish.yml -R "$GITHUB_REPOSITORY"
        echo "failure $n in a row: publish.yml is off until it is enabled and run by hand" >&2
        exit 1 ;;
    *)
        echo "usage: $0 due | failed | ok" >&2
        exit 1 ;;
esac

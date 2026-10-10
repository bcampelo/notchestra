#!/bin/bash
# Fake GitHub CLI for tests. Never talks to GitHub.
#
# Env:
#   FAKE_GH_LOG        appends one line per call with the arguments (absolute path)
#   FAKE_GH_BODY       copies the --body-file of `pr create` here (absolute path)
#   FAKE_GH_AUTH_EXIT  exit code of `auth status` (default 0)
#   FAKE_GH_EXISTING   URL printed by `pr view` (an open pull request); without it `pr view` fails
#   FAKE_GH_CREATE_EXIT exit code of `pr create` (default 0)
#   FAKE_GH_URL        URL printed by `pr create` (default https://github.com/acme/demo/pull/7)
set -u
[[ -n "${FAKE_GH_LOG:-}" ]] && echo "$*" >> "$FAKE_GH_LOG"

case "${1:-} ${2:-}" in
"auth status")
    code="${FAKE_GH_AUTH_EXIT:-0}"
    if [[ "$code" != "0" ]]; then
        echo "You are not logged into any GitHub hosts. To log in, run: gh auth login" >&2
    else
        echo "github.com: Logged in to github.com account test (keyring)" >&2
    fi
    exit "$code"
    ;;
"pr view")
    if [[ -n "${FAKE_GH_EXISTING:-}" ]]; then
        echo "$FAKE_GH_EXISTING"
        exit 0
    fi
    echo "no pull requests found for branch \"$3\"" >&2
    exit 1
    ;;
"repo view")
    echo "main"
    ;;
"pr create")
    body=""
    while [[ $# -gt 0 ]]; do
        if [[ "$1" == "--body-file" ]]; then body="$2"; fi
        shift
    done
    [[ -n "${FAKE_GH_BODY:-}" && -n "$body" ]] && cp "$body" "$FAKE_GH_BODY"
    code="${FAKE_GH_CREATE_EXIT:-0}"
    if [[ "$code" != "0" ]]; then
        echo "pull request create failed: GraphQL: No commits between main and the branch" >&2
        exit "$code"
    fi
    echo "Creating pull request for the branch into main in acme/demo"
    echo "${FAKE_GH_URL:-https://github.com/acme/demo/pull/7}"
    ;;
*)
    echo "unknown command $*" >&2
    exit 1
    ;;
esac

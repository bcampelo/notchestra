#!/bin/bash
# Fake interactive agent for terminal sessions (no AI is called).
# Prints what a session check needs to see (tty, TERM, folder, arguments), then answers each line:
#   exit N        exits with code N
#   paste-on      turns bracketed paste on (ESC[?2004h), like claude and kiro-cli do
#   anything else is echoed back as "got: <line>"
# With bracketed paste on, a pasted block arrives between ESC[200~ and ESC[201~ and is echoed as
# "pasted: <text>" without being taken as a submitted line.
if [ -t 0 ]; then tty_state=yes; else tty_state=no; fi
printf '\033[1;35mfake agent\033[0m ready\n'
printf 'tty: %s\n' "$tty_state"
printf 'TERM=%s\n' "$TERM"
printf 'pwd=%s\n' "$(pwd)"
printf 'args=%s\n' "$*"
printf 'NO_COLOR=%s\n' "${NO_COLOR:-unset}"

while IFS= read -r line; do
    case "$line" in
        "exit "*) exit "${line#exit }" ;;
        paste-on) printf '\033[?2004h'; echo "paste: on" ;;
        *$'\033[200~'*)
            text="${line#*$'\033[200~'}"
            echo "pasted: ${text%$'\033[201~'*}" ;;
        *) echo "got: $line" ;;
    esac
done

#!/bin/bash
# Fake interactive agent for terminal sessions (no AI is called).
# Prints what a session check needs to see (tty, TERM, folder, arguments), then answers each line:
#   exit N        exits with code N
#   paste-on      turns bracketed paste on (ESC[?2004h) and, like claude and kiro-cli, puts the tty in
#                 raw mode: only Enter (CR) submits, newlines inside a paste stay in the message
#   anything else is echoed back as "got: <line>"
# With bracketed paste on, a pasted block arrives between ESC[200~ and ESC[201~ and, once Enter is
# pressed, is echoed as "pasted: <text>" with its newlines shown as " | ".
if [ -t 0 ]; then tty_state=yes; else tty_state=no; fi
printf '\033[1;35mfake agent\033[0m ready\n'
printf 'tty: %s\n' "$tty_state"
printf 'TERM=%s\n' "$TERM"
printf 'pwd=%s\n' "$(pwd)"
printf 'args=%s\n' "$*"
printf 'NO_COLOR=%s\n' "${NO_COLOR:-unset}"

answer() {
    local line="$1"
    case "$line" in
        "exit "*) exit "${line#exit }" ;;
        *$'\033[200~'*)
            local text="${line#*$'\033[200~'}"
            text="${text%$'\033[201~'*}"
            echo "pasted: ${text//$'\n'/ | }" ;;
        *) echo "got: $line" ;;
    esac
}

while IFS= read -r line; do
    if [ "$line" = "paste-on" ]; then
        printf '\033[?2004h'
        echo "paste: on"
        break
    fi
    answer "$line"
done

# Raw mode: read byte by byte, submit on CR only. dd is used because `read -n 1` in macOS's
# bash 3.2 does not return in this mode. Command substitution drops a newline byte, so an empty
# result means "\n" (a NUL byte would also come back empty; agents never receive one here).
stty -icanon -icrnl -echo min 1 2>/dev/null
buffer=""
while true; do
    char=$(dd bs=1 count=1 2>/dev/null; printf x)
    char="${char%x}"
    [ -z "$char" ] && exit 0 # EOF
    if [ "$char" = $'\r' ]; then
        printf '\r\n'
        answer "$buffer"
        buffer=""
    else
        buffer+="$char"
    fi
done

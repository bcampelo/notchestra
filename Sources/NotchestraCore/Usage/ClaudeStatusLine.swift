import Foundation

/// The status line script for Claude Code. Claude pipes the status JSON to it after each answer;
/// the script saves it (only when it has `rate_limits`) to `usage/claude.json` as
/// `{"captured_at": <epoch>, "status": <status JSON>}` for `ClaudeUsageSource`, then prints one line.
/// With a previous status line, it runs that command with the same input and prints its output instead.
///
/// Plain `/bin/sh` with `grep` and `tr`, no jq or python: it must run on a clean Mac.
public enum ClaudeStatusLine {
    /// Marker to recognize a script written by Notchestra.
    static let marker = "# notchestra-claude-statusline"

    public static func script(usageFile: URL, previousCommand: String?) -> String {
        """
        #!/bin/sh
        \(marker)
        # Written by Notchestra (Ajustes > Limites de uso). Saves Claude Code's rate limits for the app
        # and prints a short status line. Turn it off in Ajustes instead of editing this file.
        LC_ALL=C
        export LC_ALL
        OUT=\(quoted(usageFile.path))
        PREVIOUS=\(quoted(previousCommand ?? ""))

        input=$(cat)
        case "$input" in
          *'"rate_limits"'*)
            mkdir -p "$(dirname "$OUT")" 2>/dev/null
            tmp="$OUT.$$.tmp"
            if printf '{"captured_at":%s,"status":%s}\\n' "$(date +%s)" "$input" > "$tmp" 2>/dev/null; then
              mv -f "$tmp" "$OUT"
            else
              rm -f "$tmp"
            fi
            ;;
        esac

        if [ -n "$PREVIOUS" ]; then
          printf '%s' "$input" | /bin/sh -c "$PREVIOUS"
          exit $?
        fi

        percent() {
          printf '%s' "$input" | tr -d '\\n' \\
            | grep -o "\\"$1\\"[[:space:]]*:[[:space:]]*{[^}]*" \\
            | grep -o '"used_percentage"[[:space:]]*:[[:space:]]*[0-9.]*' \\
            | grep -o '[0-9.]*$' | head -n 1
        }
        five=$(percent five_hour)
        week=$(percent seven_day)
        line=""
        [ -n "$five" ] && line="5h $(printf '%.0f' "$five")%"
        [ -n "$week" ] && line="${line:+$line · }7d $(printf '%.0f' "$week")%"
        printf '%s\\n' "${line:-Notchestra}"

        """
    }

    /// Single-quoted for `sh`, safe for any content.
    static func quoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

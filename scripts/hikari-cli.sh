#!/bin/bash
set -euo pipefail

# Lightweight CLI wrapper around Hikari's hikari:// URL scheme.
# Install: ln -sf "$(pwd)/scripts/hikari-cli.sh" /usr/local/bin/hikari

CMD="${1:-help}"
ARG="${2:-}"

enc() {
    python3 -c 'import urllib.parse,sys; print(urllib.parse.quote(sys.argv[1]))' "$1"
}

case "$CMD" in
    next|pause|resume|play|toggle|shuffle|mute|unmute|clean)
        open -g "hikari://${CMD}"
        ;;
    set)
        [ -n "$ARG" ] || { echo "Usage: hikari set <name>"; exit 1; }
        open -g "hikari://set?name=$(enc "$ARG")"
        ;;
    preset)
        [ -n "$ARG" ] || { echo "Usage: hikari preset <original|focus|night|cinema>"; exit 1; }
        open -g "hikari://preset?name=$(enc "$ARG")"
        ;;
    playlist)
        [ -n "$ARG" ] || { echo "Usage: hikari playlist <name|stop>"; exit 1; }
        if [ "$ARG" = "stop" ]; then
            open -g "hikari://playlist?action=stop"
        else
            open -g "hikari://playlist?name=$(enc "$ARG")"
        fi
        ;;
    *)
        echo "Hikari CLI — usage:"
        echo "  hikari next | pause | resume | toggle | shuffle | mute | unmute | clean"
        echo "  hikari set <wallpaper name>"
        echo "  hikari preset <original|focus|night|cinema>"
        echo "  hikari playlist <name|stop>"
        ;;
esac

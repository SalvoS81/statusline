#!/usr/bin/env bash
# Installa la statusline bash per Claude Code
# Copia lo script in ~/.claude/ e aggiorna ~/.claude/settings.json

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/.claude/statusline-command.sh"
SETTINGS="$HOME/.claude/settings.json"

# --- Copia lo script ---
cp "$SCRIPT_DIR/statusline-command.sh" "$DEST"
chmod +x "$DEST"
echo "✓ Script copiato in $DEST"

# --- Aggiorna settings.json ---
if [ ! -f "$SETTINGS" ]; then
    echo '{}' > "$SETTINGS"
fi

# Determina il comando corretto per la piattaforma
if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" || -n "$WINDIR" ]]; then
    # Windows (Git Bash / MSYS2): usa il path Windows con bash.exe
    DEST_WIN=$(cygpath -w "$DEST" 2>/dev/null || echo "$DEST")
    CMD="bash \"$DEST_WIN\""
else
    CMD="\"$DEST\""
fi

# Usa jq se disponibile, altrimenti Python
if command -v jq &>/dev/null; then
    tmp=$(mktemp)
    jq --arg cmd "$CMD" '.statusLine = {"type": "command", "command": $cmd}' "$SETTINGS" > "$tmp"
    mv "$tmp" "$SETTINGS"
elif command -v python3 &>/dev/null; then
    python3 - "$SETTINGS" "$CMD" <<'EOF'
import json, sys
path, cmd = sys.argv[1], sys.argv[2]
with open(path) as f:
    data = json.load(f)
data['statusLine'] = {'type': 'command', 'command': cmd}
with open(path, 'w') as f:
    json.dump(data, f, indent=2)
EOF
else
    echo "⚠ jq e python3 non trovati — aggiorna manualmente settings.json:"
    echo "  \"statusLine\": { \"type\": \"command\", \"command\": \"$CMD\" }"
    exit 1
fi

echo "✓ settings.json aggiornato"
echo ""
echo "Riavvia Claude Code per applicare le modifiche."

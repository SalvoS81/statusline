#!/usr/bin/env bash
# Installa la statusline Python per Claude Code (Linux / macOS / WSL).
# Copia i due moduli in ~/.claude/statusline/ e aggiorna ~/.claude/settings.json.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST_DIR="$HOME/.claude/statusline"
SETTINGS="$HOME/.claude/settings.json"

# --- Serve un Python 3 ---
# I due moduli usano solo la stdlib, ma `int | None` nelle annotazioni chiede
# 3.10+. Meglio dirlo qui che lasciare una statusline muta senza spiegazione:
# Claude Code non mostra lo stderr di uno statusline che fallisce.
PY="${PYTHON:-python3}"
if ! command -v "$PY" &>/dev/null; then
    echo "✗ python3 non trovato. Installalo, oppure indica quale usare:" >&2
    echo "    PYTHON=/percorso/di/python3 $0" >&2
    exit 1
fi
if ! "$PY" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)'; then
    echo "✗ serve Python 3.10 o superiore (trovato: $("$PY" -V 2>&1))" >&2
    exit 1
fi

# --- Copia i moduli ---
mkdir -p "$DEST_DIR"
cp "$SCRIPT_DIR/statusline.py" "$SCRIPT_DIR/soglia_contesto.py" "$DEST_DIR/"
chmod +x "$DEST_DIR/statusline.py"
echo "✓ moduli copiati in $DEST_DIR"

# --- Aggiorna settings.json ---
# Si invoca l'interprete per nome invece di affidarsi allo shebang: uno script
# su un filesystem montato noexec, o senza bit di esecuzione, fallirebbe in
# silenzio.
CMD="$PY \"$DEST_DIR/statusline.py\""

[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"

"$PY" - "$SETTINGS" "$CMD" <<'EOF'
import json
import sys

percorso, comando = sys.argv[1], sys.argv[2]
try:
    with open(percorso, encoding="utf-8") as f:
        dati = json.load(f)
except (ValueError, OSError):
    # Un settings.json storto non va sovrascritto alla cieca: e' pieno di roba
    # che non e' nostra.
    sys.exit("✗ {} non e' un JSON leggibile: aggiornalo a mano".format(percorso))
if not isinstance(dati, dict):
    sys.exit("✗ {} non contiene un oggetto JSON".format(percorso))
dati["statusLine"] = {"type": "command", "command": comando}
with open(percorso, "w", encoding="utf-8") as f:
    json.dump(dati, f, indent=2, ensure_ascii=False)
    f.write("\n")
EOF

echo "✓ settings.json aggiornato"
echo ""
echo "Riavvia Claude Code per applicare le modifiche."

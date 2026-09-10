#!/usr/bin/env python3
"""Statusline Claude Code, identica su Windows e su Linux/WSL.

Riga 1: [modello] (branch git) cwd
Riga 2: label + barra dei tre indicatori (contesto, sessione 5h, settimana 7d)
Riga 3: percentuale e dettaglio degli stessi tre, incolonnati sotto le barre

Il payload JSON della sessione arriva su stdin.

La decisione «questo contesto merita un avviso» sta in `soglia_contesto.py`,
accanto a questo file, e viene **importata**, non lanciata come sottoprocesso:
un fork per turno costa, e su Windows `python3` e' il redirector del Microsoft
Store, non un interprete.
"""

import datetime
import json
import os
import re
import subprocess
import sys

RESET = "\033[0m"
DIM = "\033[2m"
GREEN = "\033[1;32m"
BLUE = "\033[1;34m"
YELLOW = "\033[1;33m"
RED = "\033[1;31m"
GOLD = "\033[1;38;5;220m"  # giallo oro: vicino al giallo del branch ma distinguibile

BAR_WIDTH = 10
FILLED = "█"  # block
EMPTY = "░"   # light shade
SEP = " " + DIM + "|" + RESET + " "
EMDASH = "—"
GLIFO = "⚠"   # con ripiego "!" dove il font non lo copra


def _oltre_soglia(token, finestra):
    """La decisione vive in `soglia_contesto`, qui accanto: non si riscrive.

    Risponde False anche se il modulo non c'e' o solleva: una statusline muta
    e' meglio di una statusline rotta.
    """
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        from soglia_contesto import sopra_soglia

        return sopra_soglia(token, 0, finestra)
    except Exception:
        return False


def color_for(pct):
    if pct >= 80:
        return RED
    if pct >= 50:
        return YELLOW
    return GREEN


def bar(pct):
    filled = int(round(pct / 100.0 * BAR_WIDTH))
    filled = max(0, min(BAR_WIDTH, filled))
    return FILLED * filled + EMPTY * (BAR_WIDTH - filled)


def reset_at(timestamp):
    """Orario di reset in ora locale: solo HH:MM se e' oggi, altrimenti DD/MM HH:MM."""
    try:
        when = datetime.datetime.fromtimestamp(timestamp)
    except (TypeError, ValueError, OSError, OverflowError):
        return ""
    fmt = "%H:%M" if when.date() == datetime.date.today() else "%d/%m %H:%M"
    return when.strftime(fmt)


def fmt_tokens(n):
    """Conteggio token compatto: 842, 47k, 1.3M."""
    n = int(n)
    if n >= 1000000:
        return "{:.1f}M".format(n / 1000000.0).replace(".0M", "M")
    if n >= 1000:
        return "{:.0f}k".format(n / 1000.0)
    return str(n)


def gauge(label, pct, detail=""):
    """Celle (barra, valore) di un indicatore: testo colorato + testo nudo per l'allineamento.

    Il testo nudo serve a calcolare la larghezza di colonna: len() sulle stringhe
    colorate conterebbe anche le sequenze ANSI, disallineando i separatori.
    """
    color = color_for(pct)
    pct = int(round(pct))
    bar_plain = "{} {}".format(label, bar(pct))
    bar_colored = "{dim}{label}{r} {c}{bar}{r}".format(
        dim=DIM, label=label, r=RESET, c=color, bar=bar(pct)
    )
    val_plain = "{}%".format(pct)
    val_colored = "{c}{pct}%{r}".format(c=color, pct=pct, r=RESET)
    if detail:
        val_plain += " ({})".format(detail)
        val_colored += " {dim}({detail}){r}".format(dim=DIM, detail=detail, r=RESET)
    return (bar_plain, bar_colored, val_plain, val_colored)


def placeholder(label):
    """Celle a barra vuota: i dati non sono ancora nel payload.

    context_window e rate_limits arrivano solo dopo la prima risposta API della
    sessione (e current_usage torna assente dopo /compact): senza segnaposto le
    righe 2 e 3 sparirebbero, facendo saltare l'altezza della statusline.
    """
    bar_plain = "{} {}".format(label, EMPTY * BAR_WIDTH)
    bar_colored = "{dim}{label} {bar}{r}".format(
        dim=DIM, label=label, bar=EMPTY * BAR_WIDTH, r=RESET
    )
    return (bar_plain, bar_colored, EMDASH, DIM + EMDASH + RESET)


def columns(cells):
    """Righe barre/valori con i separatori incolonnati.

    Ogni colonna e' larga quanto la piu' lunga delle sue due celle, cosi' i `|`
    restano allineati fra riga 2 e riga 3 qualunque siano i valori. L'ultima
    colonna non viene riempita, per non lasciare spazi a fine riga.
    """
    bars, values = [], []
    for i, (bar_plain, bar_colored, val_plain, val_colored) in enumerate(cells):
        if i == len(cells) - 1:
            bars.append(bar_colored)
            values.append(val_colored)
            continue
        width = max(len(bar_plain), len(val_plain))
        bars.append(bar_colored + " " * (width - len(bar_plain)))
        values.append(val_colored + " " * (width - len(val_plain)))
    return SEP.join(bars), SEP.join(values)


def ctx_raw(ctx):
    """Token occupati e finestra come interi grezzi, (None, None) se ignoti."""
    used = ctx.get("total_input_tokens")
    if used is None:
        usage = ctx.get("current_usage") or {}
        keys = ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens")
        values = [usage.get(k) for k in keys if usage.get(k) is not None]
        if not values:
            return None, None
        used = sum(values)
    return used, ctx.get("context_window_size")


def ctx_tokens(ctx):
    """Token di contesto occupati sul totale, es. '47k/1M'."""
    used, size = ctx_raw(ctx)
    if used is None:
        return ""
    if not size:
        return fmt_tokens(used)
    return "{}/{}".format(fmt_tokens(used), fmt_tokens(size))


def short_model(name):
    """'Opus 5 (1M context)' -> 'Opus 5 1M'; gli altri nomi restano invariati."""
    return re.sub(r"\s*\((\d+)M context\)", r" \1M", name)


def short_path(cwd):
    """Path completo con la sola home contratta in '~'."""
    home = os.path.expanduser("~")
    if cwd == home:
        return "~"
    if home != "/" and cwd.startswith(home + os.sep):
        return "~" + cwd[len(home):]
    return cwd


def git_branch(cwd):
    """Branch corrente, o hash breve in detached HEAD, o stringa vuota fuori da un repo."""
    for args in (["symbolic-ref", "--short", "-q", "HEAD"], ["rev-parse", "--short", "HEAD"]):
        try:
            proc = subprocess.run(
                ["git", "-C", cwd] + args,
                capture_output=True,
                text=True,
                timeout=2,
            )
        except (OSError, subprocess.SubprocessError):
            return ""
        if proc.returncode == 0 and proc.stdout.strip():
            return proc.stdout.strip()
    return ""


def _utf8():
    """Le due pipe parlano UTF-8 a prescindere dalla codepage della console.

    Claude Code invoca la statusline con stdin e stdout su pipe, e su una pipe
    Python sceglie la codifica del locale: su Windows e' cp1252. In uscita `█`
    solleverebbe UnicodeEncodeError, lasciando la statusline vuota; in ingresso
    un cwd con caratteri accentati farebbe fallire il `json.load`, che ricade
    sul payload vuoto. `errors="replace"` e' la rete: un font senza il glifo e'
    un problema del terminale, non nostro.

    In ingresso si legge `utf-8-sig`, non `utf-8`: un BOM davanti al JSON e'
    tre byte che `json.load` rifiuta, e il sintomo — statusline tutta a
    segnaposto, senza un errore da nessuna parte — non porta alla causa. Chi
    genera il payload con gli strumenti di Windows lo antepone senza dirlo.
    """
    for flusso, codifica in ((sys.stdin, "utf-8-sig"), (sys.stdout, "utf-8")):
        try:
            flusso.reconfigure(encoding=codifica, errors="replace")
        except (AttributeError, OSError, ValueError):
            pass


def main():
    _utf8()
    try:
        data = json.load(sys.stdin)
    except (ValueError, OSError):
        data = {}

    # Fallback: col payload illeggibile la riga 1 uscirebbe vuota. Il cwd del
    # processo e' quello da cui Claude Code invoca la statusline, e il modello
    # diventa '?' invece di sparire, cosi' la riga resta leggibile e allineata.
    cwd = data.get("workspace", {}).get("current_dir") or data.get("cwd") or ""
    if not cwd:
        try:
            cwd = os.getcwd()
        except OSError:
            cwd = ""

    parts = []
    model = (data.get("model") or {}).get("display_name")
    label = short_model(model) if model else "?"
    parts.append("{c}[{model}]{r}".format(c=GOLD, model=label, r=RESET))
    branch = git_branch(cwd) if cwd else ""
    if branch:
        parts.append("{y}({branch}){r}".format(y=YELLOW, branch=branch, r=RESET))
    if cwd:
        parts.append("{b}{cwd}{r}".format(b=BLUE, cwd=short_path(cwd), r=RESET))
    print(" ".join(parts))

    cells = []
    ctx = data.get("context_window") or {}
    ctx_pct = ctx.get("used_percentage")
    if ctx_pct is None and ctx.get("remaining_percentage") is not None:
        ctx_pct = 100 - ctx["remaining_percentage"]
    if ctx_pct is not None:
        bar_plain, bar_colored, val_plain, val_colored = gauge("ctx", ctx_pct, ctx_tokens(ctx))
        used, size = ctx_raw(ctx)
        if used is not None and _oltre_soglia(used, size):
            val_plain = "{} {}".format(GLIFO, val_plain)
            val_colored = "{} {}".format(GLIFO, val_colored)
        cells.append((bar_plain, bar_colored, val_plain, val_colored))
    else:
        cells.append(placeholder("ctx"))

    limits = data.get("rate_limits") or {}
    for label, key in (("session", "five_hour"), ("week", "seven_day")):
        window = limits.get(key)
        if isinstance(window, dict) and window.get("used_percentage") is not None:
            when = reset_at(window["resets_at"]) if window.get("resets_at") else ""
            detail = "→" + when if when else ""
            cells.append(gauge(label, window["used_percentage"], detail))
        else:
            cells.append(placeholder(label))

    bars, values = columns(cells)
    print(bars)
    print(values)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Quando il contesto di una sessione Claude Code merita un avviso.

Nessun repo, nessun transcript, nessuna libreria esterna: solo la stdlib,
`~/.claude/settings.json` e la configurazione dell'utente. Serve alla
statusline, che chiama `sopra_soglia()` **in-process** invece di lanciare un
sottoprocesso a ogni turno.

Due grandezze, due cose protette:
  * il **tetto di costo** e' assoluto: oltre tot token per turno si paga troppo;
  * il **preavviso sull'autocompact** e' l'unico modo di parlare prima che
    Claude Code compatti da se'.
La soglia e' il `min` dei due, cosi' il termine di costo resta vivo anche dove
l'autocompact e' lontano.

Chi chiama passa i token che ha gia' in mano: qui non si aprono transcript.
"""

from __future__ import annotations

import json
import os
from pathlib import Path

__all__ = [
    "configurazione",
    "finestra",
    "soglia_compact",
    "soglia_glifo",
    "sopra_soglia",
    "tetto",
]

# --- Parametri, coi loro default ------------------------------------------

SOGLIA_COSTO = 170_000
FRAZIONE = 0.85
MARGINE = 20_000
FINESTRA_DEFAULT = 200_000
TETTO = 3

_DEFAULT = {
    "soglia": SOGLIA_COSTO,
    "margine": MARGINE,
    "pause_max": TETTO,
    "finestra": FINESTRA_DEFAULT,
}
_AMBIENTE = {
    "soglia": "CLAUDE_CONTESTO_SOGLIA",
    "margine": "CLAUDE_CONTESTO_MARGINE",
    "pause_max": "CLAUDE_CONTESTO_PAUSE_MAX",
    "finestra": "CLAUDE_CONTESTO_FINESTRA",
}
FILE_UTENTE = "contesto.json"

# Il contesto che resta subito dopo una compattazione, misurato: 42-73k. Una
# soglia sotto questo pavimento terrebbe il glifo sempre acceso.
PAVIMENTO_POST_COMPATTAZIONE = 73_000

VAR_MAX_OUTPUT = "CLAUDE_CODE_MAX_OUTPUT_TOKENS"
VAR_FINESTRA_COMPACT = "CLAUDE_CODE_AUTO_COMPACT_WINDOW"
VAR_DISABLE_COMPACT = "DISABLE_COMPACT"
VAR_DISABLE_AUTO_COMPACT = "DISABLE_AUTO_COMPACT"

# I valori che il parser di flag del bundle considera veri, dopo
# `String(v).toLowerCase().trim()`.
FLAG_VERI = frozenset({"1", "true", "yes", "on"})

# La banda in cui il bundle stringe la finestra quando arriva dall'ambiente.
# Sono i due estremi che anche il comando `/autocompact` accetta.
FINESTRA_MIN_AMBIENTE = 100_000
FINESTRA_MAX_AMBIENTE = 1_000_000

RISERVA_FISSA = 13_000
MAX_OUTPUT_CAP = 20_000
MAX_OUTPUT_DEFAULT = 32_000


# --- Lettura prudente ------------------------------------------------------

def _intero_positivo(valore: object) -> int | None:
    """`None` per tutto cio' che non e' un intero positivo, senza sollevare."""
    if isinstance(valore, bool) or not isinstance(valore, (int, str)):
        return None
    try:
        n = int(valore)
    except (TypeError, ValueError):
        return None
    return n if n > 0 else None


def _in_claude(nome: str) -> Path:
    """Un file dentro `~/.claude/`, risolto **a ogni chiamata**.

    Non e' una costante di modulo di proposito: `Path.home()` legge l'ambiente
    una volta sola, e una costante calcolata all'import fisserebbe la home del
    momento in cui il modulo entra in memoria.
    """
    return Path.home() / ".claude" / nome


def _file_utente() -> dict[str, int]:
    """`~/.claude/contesto.json`, o `{}` se manca, e' illeggibile o e' storto.

    Nessuna eccezione e nessun rosso: un JSON con una virgola di troppo non
    deve rompere una statusline che gira a ogni turno. Le chiavi non intere
    vengono scartate una per una: un `margine` sbagliato non deve buttare via
    una `soglia` valida.
    """
    try:
        dati = json.loads(_in_claude(FILE_UTENTE).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    if not isinstance(dati, dict):
        return {}
    return {k: n for k in _DEFAULT if (n := _intero_positivo(dati.get(k))) is not None}


def configurazione() -> dict[str, tuple[int, str]]:
    """I parametri vigenti con la loro provenienza.

    Precedenza: ambiente > `~/.claude/contesto.json` > default nel codice. La
    provenienza fa parte del contratto perche' la diagnosi «il glifo non si
    accende» si risolve sapendo **quale** dei tre livelli ha parlato.
    """
    file_utente = _file_utente()
    vigenti: dict[str, tuple[int, str]] = {}
    for chiave, default in _DEFAULT.items():
        da_env = _intero_positivo(os.environ.get(_AMBIENTE[chiave]))
        if da_env is not None:
            vigenti[chiave] = (da_env, "ambiente")
        elif chiave in file_utente:
            vigenti[chiave] = (file_utente[chiave], "file utente")
        else:
            vigenti[chiave] = (default, "default")
    return vigenti


def finestra(valore: int | None = None) -> int:
    """La finestra del **modello**: quella passata, o quella configurata.

    E' un parametro e non una costante perche' il JSON della statusline la
    porta in `context_window.context_window_size`, e cambia col modello.
    """
    return valore if valore is not None else configurazione()["finestra"][0]


def tetto() -> int:
    """Quante compattazioni al massimo prima di smettere di avvisare.

    Anti-loop, non budget: dopo una compattazione il contesto risale, e senza
    tetto una sessione lunga oscillerebbe intorno alla soglia.
    """
    return configurazione()["pause_max"][0]


# --- Come Claude Code risolve le proprie impostazioni ----------------------

def _impostazioni_claude() -> dict[str, object]:
    """`~/.claude/settings.json`, o `{}`. Non e' nostro: non lo scriviamo mai.

    **Limite noto, non coperto**: Claude Code non legge un file solo. Risolve
    le chiavi su una catena di scope (policy, utente, progetto, locale, flag) e
    per alcune chiavi legacy ricade su `~/.claude.json`. Qui si legge il solo
    scope utente: una finestra o uno spegnimento dichiarati a livello di
    progetto restano invisibili e la soglia resta quella del default.
    """
    try:
        dati = json.loads(_in_claude("settings.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return dati if isinstance(dati, dict) else {}


def _da_blocco_env(impostazioni: dict[str, object], nome: str) -> object:
    """Una variabile dal blocco `env` di `settings.json`, o `None`.

    Non e' una fonte inventata: Claude Code riversa quel blocco dentro
    `process.env` con un `Object.assign`, cioe' **scavalca** il valore che
    l'ambiente reale gia' aveva. Da qui la precedenza qui sotto.
    """
    blocco = impostazioni.get("env")
    return blocco.get(nome) if isinstance(blocco, dict) else None


def _var_ambiente(impostazioni: dict[str, object], nome: str) -> object:
    """Una variabile d'ambiente con la precedenza di Claude Code.

    Blocco `env` di `settings.json`, poi ambiente reale. Le due letture non
    sono in alternativa fra pari: il blocco occupa **lo stesso slot**
    dell'ambiente e lo sovrascrive. Da qui la differenza con un `or` fra i due
    valori: se il blocco dichiara il nome con un valore storto, l'ambiente
    reale e' gia' stato coperto e non torna piu'. Percio' la scelta della fonte
    guarda la **presenza** nel blocco, non la validita' del suo valore.

    Torna il valore **grezzo**: chi cerca una finestra vuole un intero, chi
    cerca uno spegnimento guarda la verita' della stringa, e le due letture non
    coincidono (`"0"`).
    """
    grezzo = _da_blocco_env(impostazioni, nome)
    return os.environ.get(nome) if grezzo is None else grezzo


def _da_ambiente(impostazioni: dict[str, object], nome: str) -> int | None:
    """`_var_ambiente` filtrata a intero positivo."""
    return _intero_positivo(_var_ambiente(impostazioni, nome))


def _flag_vero(valore: object) -> bool:
    """Il parser di flag del bundle, riscritto.

    Non e' `bool(valore)`: `"0"` e `"false"` sono stringhe non vuote, vere per
    Python come per JavaScript, e qui devono valere **falso**.
    """
    if isinstance(valore, bool):
        return valore
    if not valore:
        return False
    return str(valore).strip().lower() in FLAG_VERI


def _autocompact_attivo(impostazioni: dict[str, object]) -> bool:
    """Le tre strade di spegnimento dell'autocompact, con le loro asimmetrie.

    `DISABLE_COMPACT` passa dal parser di flag, `DISABLE_AUTO_COMPACT` e' la
    verita' JS nuda della stringa: `DISABLE_AUTO_COMPACT=0` spegne
    l'autocompact, `DISABLE_COMPACT=0` no. L'asimmetria e' del programma che
    stiamo rispecchiando, e uniformarla sarebbe inventare.

    La chiave `autoCompactEnabled` di `settings.json` vale `True` se assente, e
    qualunque valore falsy la spegne.
    """
    if _flag_vero(_var_ambiente(impostazioni, VAR_DISABLE_COMPACT)):
        return False
    grezzo = _var_ambiente(impostazioni, VAR_DISABLE_AUTO_COMPACT)
    if grezzo not in (None, "", False):
        return False
    return bool(impostazioni.get("autoCompactEnabled", True))


def _max_output(impostazioni: dict[str, object]) -> int:
    """Il tetto di output per turno, dalla fonte che Claude Code legge davvero.

    `maxOutputTokens` **non e' una chiave di `settings.json`**: il valore
    effettivo lo risolve l'ambiente, piu' il blocco `env` che nell'ambiente
    viene riversato. Il cap per modello non e' replicato: il chiamante fa
    comunque `min(max_output, MAX_OUTPUT_CAP)`.
    """
    return _da_ambiente(impostazioni, VAR_MAX_OUTPUT) or MAX_OUTPUT_DEFAULT


# --- Le soglie -------------------------------------------------------------

def soglia_compact(finestra_modello: int | None = None) -> int | None:
    """Il punto in cui Claude Code compatta da se', o `None` se non lo fa.

        finestra_effettiva = min(finestra_modello, autoCompactWindow)
                             - min(max_output, 20_000)
        soglia_compact     = finestra_effettiva - 13_000

    `None` vuol dire «non determinabile» e nella formula di `soglia_glifo` si
    comporta da `+infinito`. Non e' zero e non e' un valore prudente inventato:
    con l'autocompact spento non scatta nulla, e un preavviso per un evento che
    non accade e' rumore.

    Le fonti della finestra sono **tre**, in quest'ordine:
      1. blocco `env` di `settings.json`, chiave `CLAUDE_CODE_AUTO_COMPACT_WINDOW`
      2. ambiente reale, stessa variabile
      3. chiave top-level `autoCompactWindow` di `settings.json`

    Il clamp in [`FINESTRA_MIN_AMBIENTE`, `FINESTRA_MAX_AMBIENTE`] vale **solo**
    per le prime due, che sono il ramo `env`: sulla chiave top-level il bundle
    fa solo un `min`, senza passare dal validatore. Estenderlo a tutte e due
    sarebbe una simmetria inventata.

    **Questo e' codice di un altro programma riscritto qui**: se una release lo
    cambia, questa funzione va rimisurata.
    """
    impostazioni = _impostazioni_claude()
    if not _autocompact_attivo(impostazioni):
        return None
    dall_ambiente = _da_ambiente(impostazioni, VAR_FINESTRA_COMPACT)
    configurata: int | None
    if dall_ambiente is not None:
        configurata = min(
            max(dall_ambiente, FINESTRA_MIN_AMBIENTE), FINESTRA_MAX_AMBIENTE
        )
    else:
        configurata = _intero_positivo(impostazioni.get("autoCompactWindow"))
    if configurata is None:
        return None
    max_output = _max_output(impostazioni)
    effettiva = min(finestra(finestra_modello), configurata) - min(
        max_output, MAX_OUTPUT_CAP
    )
    return effettiva - RISERVA_FISSA


def soglia_glifo(finestra_modello: int | None = None) -> tuple[int, str]:
    """`min(soglia_costo, soglia_compact - margine)`, col motivo.

    Un `min`, non un `if`: il termine di costo resta vivo anche dove
    l'autocompact e' lontano. Il motivo fa parte del contratto perche' i due
    termini danno lo stesso numero in casi diversi, e la diagnosi ha bisogno di
    sapere quale ha vinto.
    """
    conf = configurazione()
    costo = min(conf["soglia"][0], int(FRAZIONE * finestra(finestra_modello)))
    compact = soglia_compact(finestra_modello)
    if compact is None:
        return costo, "comanda: tetto di costo (nessun autocompact rilevabile)"
    preavviso = compact - conf["margine"][0]
    if preavviso >= costo:
        return costo, "comanda: tetto di costo"
    if preavviso < PAVIMENTO_POST_COMPATTAZIONE:
        return preavviso, (
            f"degenere: {preavviso} e' sotto il contesto che resta dopo una "
            f"compattazione (42-73k misurati); il glifo sarebbe sempre acceso"
        )
    return preavviso, "comanda: preavviso sull'autocompact"


def sopra_soglia(
    token: int | None, compattazioni: int = 0, finestra_token: int | None = None
) -> bool:
    """La decisione, in un posto solo, per tutti i chiamanti.

    `token is None` risponde **no**: «non lo so» non e' «sopra soglia», e
    accendere un avviso su un'ignoranza sarebbe la peggiore delle due scelte.
    Il tetto raggiunto risponde no: vedi `tetto()`.

    La soglia e' quella di `soglia_glifo`, che tiene conto dell'autocompact,
    **non** il solo termine di costo di `configurazione()`.
    """
    if token is None:
        return False
    if compattazioni >= tetto():
        return False
    valore, _ = soglia_glifo(finestra_token)
    return token > valore


def _diagnosi(argv: list[str] | None = None) -> int:
    """`python soglia_contesto.py [--token N] [--finestra M]`: perche' il glifo.

    Non serve alla statusline, che importa il modulo. Serve a rispondere a «il
    glifo non si accende» senza indovinare.
    """
    import argparse

    p = argparse.ArgumentParser(description="Diagnosi della soglia di contesto.")
    p.add_argument("--token", type=int)
    p.add_argument("--finestra", type=int)
    p.add_argument("--compattazioni", type=int, default=0)
    args = p.parse_args(argv)

    for chiave, (valore, fonte) in configurazione().items():
        print("{:<12} {:>10}  ({})".format(chiave, valore, fonte))
    compact = soglia_compact(args.finestra)
    print("{:<12} {:>10}  ({})".format(
        "autocompact",
        compact if compact is not None else "-",
        "" if compact is not None else "nessun autocompact rilevabile",
    ))
    valore, motivo = soglia_glifo(args.finestra)
    print("{:<12} {:>10}  ({})".format("soglia", valore, motivo))
    if args.token is not None:
        acceso = sopra_soglia(args.token, args.compattazioni, args.finestra)
        print("{:<12} {:>10}  (glifo {})".format(
            "token", args.token, "ACCESO" if acceso else "spento"))
        return 0 if acceso else 1
    return 0


if __name__ == "__main__":
    raise SystemExit(_diagnosi())

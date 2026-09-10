# statusline

Statusline per [Claude Code](https://claude.com/claude-code), su Windows e su Linux/macOS/WSL.

Claude Code invia alla statusline un payload JSON su stdin a ogni turno; lo script
stampa le righe da mostrare. Qui dentro ci sono **due versioni**, che risolvono lo
stesso problema in due momenti diversi della vita del programma.

| | [`v2-python/`](v2-python/) | [`v1-shell/`](v1-shell/) |
|---|---|---|
| Linguaggio | Python 3.10+ | PowerShell + Bash (due file gemelli) |
| Righe | 3 | 2 |
| Limiti d'uso 5h/7d | dal payload | da una chiamata HTTP all'API OAuth |
| Costo e durata API | no | sì |
| Avviso di contesto | sì, con soglia calcolata | no |
| Stato | mantenuta | archivio |

Se non hai motivi per preferire l'altra, prendi la **v2**.

---

## v2 — Python

```
[Opus 5 1M] (versione-python) ~/Sviluppo/statusline
ctx ██████░░░░  | session ███░░░░░░░ | week █████████░
⚠ 62% (178k/1M) | 31% (→02:26)       | 88% (→14/09 17:33)
```

- **Riga 1** — modello, branch git, working directory (con la home contratta in `~`).
- **Riga 2** — le barre dei tre indicatori: contesto, finestra 5 ore, finestra 7 giorni.
- **Riga 3** — le percentuali e il dettaglio, **incolonnati sotto le rispettive barre**.

Le colonne restano allineate fra riga 2 e riga 3 qualunque siano i valori: la
larghezza si calcola sul testo *senza* le sequenze ANSI, che `len()` conterebbe.

Verde sotto il 50%, giallo dal 50%, rosso dall'80%. Finché il payload non porta
ancora i dati — succede prima della prima risposta API della sessione, e dopo un
`/compact` — gli indicatori restano barre vuote invece di sparire, così
l'altezza della statusline non salta.

### Il glifo ⚠

Compare accanto alla percentuale di contesto quando conviene compattare **al
prossimo confine di task**. La soglia non è una percentuale fissa: è

```
min( tetto_di_costo , soglia_di_autocompact − margine )
```

Due grandezze diverse, due cose protette. Il **tetto di costo** è assoluto —
oltre tot token per turno si paga troppo, a prescindere da quanto sia grande la
finestra. Il **preavviso sull'autocompact** è l'unico modo di dire qualcosa
*prima* che Claude Code compatti da sé, ricostruendo la formula che usa:

```
finestra_effettiva = min(finestra_modello, autoCompactWindow) − min(max_output, 20k)
soglia_autocompact = finestra_effettiva − 13k
```

Un `min` e non un `if`: il termine di costo resta vivo anche dove l'autocompact
è lontano. Se l'autocompact è spento — via `DISABLE_COMPACT`,
`DISABLE_AUTO_COMPACT` o `autoCompactEnabled` — il secondo termine sparisce e
comanda il solo tetto di costo: un preavviso per un evento che non accade
sarebbe rumore.

> Il calcolo dell'autocompact rispecchia il comportamento interno di Claude
> Code, che non è un'interfaccia pubblica. Se una release lo cambia, va
> rimisurato. Sbagliarlo non rompe nulla: il glifo si accende o si spegne un po'
> prima del dovuto.

### Perché il glifo non si accende (o non si spegne)

`soglia_contesto.py` è anche eseguibile, e dice quale dei tre livelli di
configurazione ha parlato:

```console
$ python3 ~/.claude/statusline/soglia_contesto.py --token 178000 --finestra 1000000
soglia           170000  (default)
margine           20000  (default)
pause_max             3  (default)
finestra         200000  (default)
autocompact           -  (nessun autocompact rilevabile)
soglia           170000  (comanda: tetto di costo (nessun autocompact rilevabile))
token            178000  (glifo ACCESO)
```

Esce `0` se il glifo si accenderebbe, `1` altrimenti.

### Configurazione

Tutto ha un default sensato e niente è obbligatorio. Precedenza: **ambiente >
`~/.claude/contesto.json` > default nel codice**.

| Chiave | Variabile d'ambiente | Default | Cosa fa |
|---|---|---|---|
| `soglia` | `CLAUDE_CONTESTO_SOGLIA` | `170000` | tetto di costo per turno, in token |
| `margine` | `CLAUDE_CONTESTO_MARGINE` | `20000` | quanto anticipare l'autocompact |
| `pause_max` | `CLAUDE_CONTESTO_PAUSE_MAX` | `3` | dopo quante compattazioni smettere di avvisare |
| `finestra` | `CLAUDE_CONTESTO_FINESTRA` | `200000` | finestra da assumere se il payload non la porta |

```json
{
  "soglia": 150000,
  "margine": 25000
}
```

Un file assente, illeggibile o storto vale `{}` senza un rumore: una virgola di
troppo non deve rompere qualcosa che gira a ogni turno. Le chiavi non valide
vengono scartate una per una, così un `margine` sbagliato non butta via una
`soglia` buona.

Il tetto `pause_max` è anti-loop, non budget: dopo una compattazione il
contesto risale, e senza tetto una sessione lunga oscillerebbe intorno alla
soglia riaccendendo il glifo all'infinito.

### Installazione

Serve **Python 3.10 o superiore**, e nient'altro: i due moduli usano solo la
libreria standard.

<details open>
<summary><b>Linux / macOS / WSL</b></summary>

```bash
git clone https://github.com/SalvoS81/statusline.git
cd statusline/v2-python
./install.sh
```

Per usare un interprete diverso da `python3`:

```bash
PYTHON=/usr/local/bin/python3.12 ./install.sh
```
</details>

<details open>
<summary><b>Windows</b></summary>

```powershell
git clone https://github.com/SalvoS81/statusline.git
cd statusline\v2-python
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

Prendi Python da [python.org](https://www.python.org/downloads/), **non** dal
Microsoft Store: quello dello Store lascia sul `PATH` un `python3` che è un
redirector verso lo Store, non un interprete.
</details>

L'installer copia `statusline.py` e `soglia_contesto.py` in
`~/.claude/statusline/` e scrive la sola chiave `statusLine` dentro
`~/.claude/settings.json`, lasciando il resto del file com'è. **Riavvia Claude
Code** per vedere il cambiamento.

Su una macchina con sia Windows che WSL le due home `~/.claude` sono
directory diverse: l'installazione va fatta due volte, una per lato. I file
Python sono gli stessi, cambia solo come `settings.json` invoca l'interprete.

### Disinstallazione

Togli la chiave `statusLine` da `~/.claude/settings.json` e cancella
`~/.claude/statusline/`.

---

## v1 — PowerShell e Bash

```
[Opus 5 (1M context)] 📁 statusline | 🌿 versione-python
  7d:25% 5h:█████░░░░░58% | I/O 178k/12k | ██████░░░░ 62%  190k/1000k | $1.284 | ⏱ 47s
```

Due righe, e in più **il costo della sessione e la durata cumulata delle
chiamate API**, che la v2 non mostra. Due file gemelli che producono lo stesso
output: `statusline-command.ps1` per Windows, `statusline-command.sh` per
Linux/macOS/WSL.

Nell'esempio i valori `7d` e `5h` non corrispondono a quelli del payload usato
per generarlo: arrivano dalla rete, non da stdin. È il punto qui sotto.

> [!IMPORTANT]
> Per i limiti 5h/7d questa versione legge il token OAuth da
> `~/.claude/.credentials.json` e chiama `api.anthropic.com/api/oauth/usage`,
> con cache di 60s in `~/.claude/.usage-cache.json` (5 minuti di backoff dopo un
> errore). È il motivo principale per cui è in archivio: **quei dati oggi
> arrivano già nel payload**, sotto `rate_limits`, e la v2 li legge da lì senza
> toccare le credenziali né la rete.

Serve `git` nel `PATH` per il branch; su Linux serve anche `jq` **oppure**
`python3` per l'installer.

### Installazione

```bash
cd statusline/v1-shell && ./install.sh          # Linux / macOS / WSL
```
```powershell
cd statusline\v1-shell; .\install.ps1           # Windows
```

---

## Il payload

Entrambe le versioni leggono lo stesso JSON da stdin. I campi usati:

| Campo | Usato da |
|---|---|
| `model.display_name` | entrambe |
| `workspace.current_dir`, `cwd` | entrambe |
| `context_window.used_percentage` | entrambe |
| `context_window.total_input_tokens`, `.context_window_size` | entrambe |
| `context_window.current_usage.*` | v2, come ripiego quando manca `total_input_tokens` |
| `rate_limits.five_hour`, `.seven_day` | v2 |
| `cost.total_cost_usd`, `.total_api_duration_ms` | v1 |

Per provarne una senza aspettare un turno di Claude Code, dalle un payload a
mano:

```bash
echo '{"model":{"display_name":"Opus 5"},"workspace":{"current_dir":"/tmp"},
"context_window":{"used_percentage":62,"total_input_tokens":178000,
"context_window_size":1000000}}' | ~/.claude/statusline/statusline.py
```

Un payload vuoto (`echo '{}'`) è il caso da non rompere mai: deve uscire
comunque il numero giusto di righe.

Attenzione a come generi il payload di prova su Windows: `Out-File -Encoding
utf8` in PowerShell 5.1 antepone un BOM, e tre byte davanti al JSON bastavano a
far uscire una statusline tutta a segnaposto senza un errore da nessuna parte.
La v2 ora legge stdin come `utf-8-sig` e li ignora; la v1 no.

## Note

I commenti nel codice sono in italiano, e restano tali.

Nessuna delle due versioni scrive mai dentro `settings.json` durante
l'esecuzione: lo leggono soltanto, e solo la v2, per capire com'è configurato
l'autocompact. A scriverlo è il solo installer.

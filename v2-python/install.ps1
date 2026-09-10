# Installa la statusline Python per Claude Code (Windows).
# Copia i due moduli in ~\.claude\statusline\ e aggiorna ~\.claude\settings.json.

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$destDir   = Join-Path $HOME ".claude\statusline"
$settings  = Join-Path $HOME ".claude\settings.json"

# --- Serve un Python 3.10+ ---
# Si preferisce il launcher `py -3` all'eseguibile: sopravvive a un
# aggiornamento di Python, che cambierebbe il path di python.exe e lascerebbe
# la statusline muta senza dire perche' (Claude Code non mostra lo stderr di
# uno statusline che fallisce).
if (Get-Command py -ErrorAction SilentlyContinue) {
    $launcher = "py -3"
    $exe = "py"; $exeArgs = @("-3")
} elseif (Get-Command python -ErrorAction SilentlyContinue) {
    $launcher = "python"
    $exe = "python"; $exeArgs = @()
} else {
    Write-Error "python non trovato. Installa Python 3.10+ da python.org (non dal Microsoft Store)."
}

$check = & $exe @exeArgs -c "import sys; print(1 if sys.version_info >= (3, 10) else 0)"
if ($check.Trim() -ne "1") {
    $trovato = & $exe @exeArgs -V
    Write-Error "serve Python 3.10 o superiore (trovato: $trovato)"
}

# --- Copia i moduli ---
New-Item -ItemType Directory -Force -Path $destDir | Out-Null
Copy-Item -Path (Join-Path $scriptDir "statusline.py") -Destination $destDir -Force
Copy-Item -Path (Join-Path $scriptDir "soglia_contesto.py") -Destination $destDir -Force
Write-Host "✓ moduli copiati in $destDir"

# --- Aggiorna settings.json ---
if (-not (Test-Path $settings)) {
    '{}' | Set-Content $settings -Encoding utf8
}

$cmd = "$launcher `"$(Join-Path $destDir 'statusline.py')`""

# L'aggiornamento lo fa Python e non ConvertTo-Json: quello di PowerShell 5.1
# riscrive tutto il file, e un settings.json pieno di chiavi altrui non e'
# posto per sorprese di serializzazione.
# Il comando viaggia in una variabile d'ambiente e non in `argv`: passando un
# argomento a un eseguibile nativo, PowerShell si mangia i doppi apici, e il
# path finirebbe nudo in settings.json — rotto per chiunque abbia uno spazio
# nel nome utente.
$env:STATUSLINE_CMD = $cmd
$env:STATUSLINE_SETTINGS = $settings

$patch = @'
import json
import os
import sys

percorso = os.environ["STATUSLINE_SETTINGS"]
comando = os.environ["STATUSLINE_CMD"]
try:
    with open(percorso, encoding="utf-8-sig") as f:
        dati = json.load(f)
except (ValueError, OSError):
    sys.exit("settings.json non e' un JSON leggibile: aggiornalo a mano")
if not isinstance(dati, dict):
    sys.exit("settings.json non contiene un oggetto JSON")
dati["statusLine"] = {"type": "command", "command": comando}
with open(percorso, "w", encoding="utf-8") as f:
    json.dump(dati, f, indent=2, ensure_ascii=False)
    f.write("\n")
'@

$tmp = Join-Path $env:TEMP "statusline-patch-settings.py"
Set-Content -Path $tmp -Value $patch -Encoding utf8
try {
    & $exe @exeArgs $tmp
    if ($LASTEXITCODE -ne 0) { Write-Error "aggiornamento di settings.json fallito" }
} finally {
    Remove-Item $tmp -ErrorAction SilentlyContinue
    Remove-Item Env:\STATUSLINE_CMD, Env:\STATUSLINE_SETTINGS -ErrorAction SilentlyContinue
}

Write-Host "✓ settings.json aggiornato"
Write-Host ""
Write-Host "Riavvia Claude Code per applicare le modifiche."

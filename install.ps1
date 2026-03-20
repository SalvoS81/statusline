# Installa la statusline PowerShell per Claude Code
# Copia lo script in ~/.claude/ e aggiorna ~/.claude/settings.json

$ErrorActionPreference = "Stop"

$scriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$dest       = Join-Path $HOME ".claude\statusline-command.ps1"
$settings   = Join-Path $HOME ".claude\settings.json"

# --- Copia lo script ---
Copy-Item -Path (Join-Path $scriptDir "statusline-command.ps1") -Destination $dest -Force
Write-Host "✓ Script copiato in $dest"

# --- Aggiorna settings.json ---
if (-not (Test-Path $settings)) {
    '{}' | Set-Content $settings -Encoding UTF8
}

$cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$dest`""

$json = Get-Content $settings -Raw | ConvertFrom-Json

# ConvertFrom-Json restituisce PSCustomObject — aggiorna o aggiungi statusLine
if ($json.PSObject.Properties['statusLine']) {
    $json.statusLine.type    = "command"
    $json.statusLine.command = $cmd
} else {
    $json | Add-Member -NotePropertyName 'statusLine' -NotePropertyValue ([PSCustomObject]@{
        type    = "command"
        command = $cmd
    })
}

$json | ConvertTo-Json -Depth 10 | Set-Content $settings -Encoding UTF8
Write-Host "✓ settings.json aggiornato"
Write-Host ""
Write-Host "Riavvia Claude Code per applicare le modifiche."

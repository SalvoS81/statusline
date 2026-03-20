# Claude Code status line - two-line layout
# Line 1: [Model] 📁 project | 🌿 branch
# Line 2: 7d:X% 5h:[bar]X% | I/O in/out | [bar] ctx%  used/total | $cost | ⏱ Xs

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$esc    = [char]27
$green  = "$esc[32m"
$yellow = "$esc[33m"
$red    = "$esc[31m"
$grey   = "$esc[90m"
$reset  = "$esc[0m"

# --- Parse JSON input ---
$input_data = $input | Out-String
try { $json = $input_data | ConvertFrom-Json } catch { $json = $null }

# --- Helpers ---
function Format-K($n) {
    if ($n -ge 1000) { "$([int]($n / 1000))k" } else { "$([int]$n)" }
}
function Make-Bar($pct, $color) {
    $filled = [Math]::Min([Math]::Round($pct / 10), 10)
    $color + ([string][char]0x2588 * $filled) + $grey + ([string][char]0x2591 * (10 - $filled)) + $reset
}
function Bar-Color($pct) {
    if ($pct -ge 85) { $red } elseif ($pct -ge 60) { $yellow } else { $green }
}
function Format-Sec($ms) {
    $s = [int]($ms / 1000)
    if ($s -ge 60) { "$([int]($s/60))m$($s % 60)s" } else { "${s}s" }
}

# --- Model ---
$model_full = if ($json.model.display_name) { $json.model.display_name } else { "Claude" }
$model      = $model_full -replace "^Claude\s+", ""

# --- Project & branch ---
$cwd     = if ($json.workspace.current_dir) { $json.workspace.current_dir } elseif ($json.cwd) { $json.cwd } else { (Get-Location).Path }
$project = Split-Path $cwd -Leaf
$branch  = git -C $cwd rev-parse --abbrev-ref HEAD 2>$null

$emoji_branch = [System.Char]::ConvertFromUtf32(0x1F33F)  # 🌿
$emoji_folder = [System.Char]::ConvertFromUtf32(0x1F4C1)  # 📁
$emoji_clock  = [System.Char]::ConvertFromUtf32(0x23F1)   # ⏱

$branch_part = if ($branch) { " ${grey}|${reset} $emoji_branch $branch" } else { "" }

# --- Context window ---
$used_pct  = if ($null -ne $json.context_window.used_percentage) { [int]$json.context_window.used_percentage } else { $null }
$win_size  = if ($json.context_window.context_window_size)       { [double]$json.context_window.context_window_size } else { 0 }
$total_in  = if ($json.context_window.total_input_tokens)        { [double]$json.context_window.total_input_tokens }  else { 0 }
$total_out = if ($json.context_window.total_output_tokens)       { [double]$json.context_window.total_output_tokens } else { 0 }
$used_tok  = $total_in + $total_out

# --- I/O tokens ---
$tokens_str = "${grey}I/O ${reset}$(Format-K $total_in)/$(Format-K $total_out)"

# --- Context bar ---
$ctx_color = if ($null -ne $used_pct) { Bar-Color $used_pct } else { $green }
$ctx_bar   = if ($null -ne $used_pct) { Make-Bar $used_pct $ctx_color } else { $grey + ([string][char]0x2591 * 10) + $reset }
$ctx_pct   = if ($null -ne $used_pct) { "${ctx_color}${used_pct}%${reset}" } else { "--" }
$ctx_str   = "$ctx_bar $ctx_pct  ${grey}$(Format-K $used_tok)/$(Format-K $win_size)${reset}"

# --- Cost ---
$cost_val = if ($json.cost.total_cost_usd) { [double]$json.cost.total_cost_usd } else { 0 }
$cost     = "${yellow}`$$($cost_val.ToString("F3", [System.Globalization.CultureInfo]::InvariantCulture))${reset}"

# --- API duration ---
$api_duration = Format-Sec ($json.cost.total_api_duration_ms -as [double])

# --- Usage limits (five_hour / seven_day via OAuth API, cached 60s / backoff 5min su errore) ---
$usage_str  = ""
$cache_path = Join-Path $HOME ".claude\.usage-cache.json"
try {
    $creds_path = Join-Path $HOME ".claude\.credentials.json"
    if (Test-Path $creds_path) {
        $token = (Get-Content $creds_path -Raw | ConvertFrom-Json).claudeAiOauth.accessToken
        if ($token) {
            $cached = $null
            if (Test-Path $cache_path) {
                $cached = Get-Content $cache_path -Raw | ConvertFrom-Json
                $ttl = if ($cached.sd -eq -1) { 300 } else { 60 }
                if (((Get-Date) - [datetime]$cached.ts).TotalSeconds -gt $ttl) { $cached = $null }
            }
            if (-not $cached) {
                try {
                    $r = Invoke-RestMethod -Uri "https://api.anthropic.com/api/oauth/usage" `
                        -Headers @{ Authorization = "Bearer $token"; "anthropic-beta" = "oauth-2025-04-20" } `
                        -TimeoutSec 3 -ErrorAction Stop
                    $cached = @{ ts = (Get-Date -Format o); sd = [int]$r.seven_day.utilization; fh = [int]$r.five_hour.utilization }
                } catch {
                    $cached = @{ ts = (Get-Date -Format o); sd = -1; fh = -1 }
                }
                $cached | ConvertTo-Json | Set-Content $cache_path
            }
            if ($cached.sd -ge 0) {
                $sd   = $cached.sd; $fh = $cached.fh
                $sd_c = Bar-Color $sd; $fh_c = Bar-Color $fh
                $usage_str = "${grey}7d:${reset}${sd_c}${sd}%${reset} ${grey}5h:${reset}$(Make-Bar $fh $fh_c)${fh_c}${fh}%${reset}"
            }
        }
    }
} catch { }

# --- Output ---
$sep   = " ${grey}|${reset} "
$line1 = "${green}[${model}]${reset} $emoji_folder ${project}${branch_part}"
$line2 = "  ${usage_str}${sep}${tokens_str}${sep}${ctx_str}${sep}${cost}${sep}${emoji_clock} ${api_duration}"

[Console]::Write("$line1`n$line2")

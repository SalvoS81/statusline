# Claude Code status line - two-line layout
# Line 1: [Model] project | branch
# Line 2: [progress bar] ctx% | cost | duration

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$esc = [char]27
$green  = "$esc[32m"
$yellow = "$esc[33m"
$red    = "$esc[31m"
$grey   = "$esc[90m"
$reset  = "$esc[0m"

# --- Parse JSON input ---
$input_data = $input | Out-String
try { $json = $input_data | ConvertFrom-Json } catch { $json = $null }

# --- Model (shorten: "Claude Sonnet 4.6" -> "Sonnet 4.6") ---
$model_full = if ($json.model.display_name) { $json.model.display_name } else { "Claude" }
$model = $model_full -replace "^Claude\s+", ""

# --- Working dir & project name ---
$cwd = if ($json.workspace.current_dir) { $json.workspace.current_dir }
       elseif ($json.cwd)               { $json.cwd }
       else                             { (Get-Location).Path }
$project = Split-Path $cwd -Leaf

# --- Git branch ---
$branch = git -C $cwd rev-parse --abbrev-ref HEAD 2>$null
$emoji_branch  = [System.Char]::ConvertFromUtf32(0x1F33F)  # 🌿
$emoji_folder  = [System.Char]::ConvertFromUtf32(0x1F4C1)  # 📁
$emoji_clock   = [System.Char]::ConvertFromUtf32(0x23F1)   # ⏱
$branch_part = if ($branch) { " | $emoji_branch $branch" } else { "" }

# --- Context usage ---
$used_pct   = if ($null -ne $json.context_window.used_percentage) { [int]$json.context_window.used_percentage } else { $null }
$total_in   = if ($json.context_window.total_input_tokens)        { [double]$json.context_window.total_input_tokens }  else { 0 }
$total_out  = if ($json.context_window.total_output_tokens)       { [double]$json.context_window.total_output_tokens } else { 0 }

# --- Cost estimate (Sonnet: $3/MTok in, $15/MTok out) ---
$cost_val = ($total_in * 3 + $total_out * 15) / 1000000
$cost = "${yellow}`$$("{0:F2}" -f $cost_val)${reset}"

# --- Duration from cost.total_duration_ms (total API time this session) ---
$duration_ms = if ($json.cost.total_duration_ms) { [double]$json.cost.total_duration_ms } else { 0 }
$duration_sec = [int]($duration_ms / 1000)
$duration = if ($duration_sec -ge 60) {
    "$([int]($duration_sec / 60))m $($duration_sec % 60)s"
} else {
    "${duration_sec}s"
}

# --- Token counts formatted (k) ---
$in_k  = if ($total_in  -ge 1000) { "$([int]($total_in  / 1000))k" } else { "$([int]$total_in)" }
$out_k = if ($total_out -ge 1000) { "$([int]($total_out / 1000))k" } else { "$([int]$total_out)" }
$tokens_str = "${grey}I/O ${in_k}/${out_k}${reset}"

# --- Progress bar (10 segments) ---
$bar_filled = if ($null -ne $used_pct) { [Math]::Min([Math]::Round($used_pct / 10), 10) } else { 0 }
$bar_color  = if ($null -ne $used_pct -and $used_pct -ge 85) { $red } else { $green }
$bar = $bar_color + ([string][char]0x2588 * $bar_filled) + $grey + ([string][char]0x2591 * (10 - $bar_filled)) + $reset

# --- Context display ---
$pct_color  = if ($null -ne $used_pct -and $used_pct -ge 85) { $red } else { $reset }
$pct_str    = if ($null -ne $used_pct) { "${pct_color}${used_pct}%${reset}" } else { "--" }

# --- Output ---
$line1 = "${green}[${model}]${reset} $emoji_folder ${project}${branch_part}"
$line2 = "  $bar $pct_str | $tokens_str | $cost | $emoji_clock $duration"

Write-Host "$line1`n$line2" -NoNewline

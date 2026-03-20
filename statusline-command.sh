#!/usr/bin/env bash
# Claude Code status line - two-line layout
# Line 1: [Model] 📁 project | 🌿 branch
# Line 2:   7d:X% 5h:[bar]X% | I/O in/out | [bar] ctx%  used/total | $cost | ⏱ Xs

input=$(cat)

# --- Colors ---
esc=$'\e'
green="${esc}[32m"
yellow="${esc}[33m"
red="${esc}[31m"
grey="${esc}[90m"
reset="${esc}[0m"

# --- Helpers ---
format_k() {
    local n=$1
    if [ "$n" -ge 1000 ] 2>/dev/null; then
        echo "$((n / 1000))k"
    else
        echo "$n"
    fi
}

make_bar() {
    local pct=$1 color=$2
    local filled=$(( pct / 10 ))
    [ "$filled" -gt 10 ] && filled=10
    local empty=$(( 10 - filled ))
    local bar="${color}"
    local i
    for ((i=0; i<filled; i++)); do bar+=$'\u2588'; done
    bar+="${grey}"
    for ((i=0; i<empty; i++)); do bar+=$'\u2591'; done
    bar+="${reset}"
    echo "$bar"
}

bar_color() {
    local pct=$1
    if [ "$pct" -ge 85 ] 2>/dev/null; then echo "$red"
    elif [ "$pct" -ge 60 ] 2>/dev/null; then echo "$yellow"
    else echo "$green"
    fi
}

format_sec() {
    local ms=$1
    local s=$(( ms / 1000 ))
    if [ "$s" -ge 60 ]; then
        echo "$((s / 60))m$((s % 60))s"
    else
        echo "${s}s"
    fi
}

# --- Model ---
model_full=$(echo "$input" | jq -r '.model.display_name // "Claude"')
model=$(echo "$model_full" | sed 's/^Claude //')

# --- Project & branch ---
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')
[ -z "$cwd" ] && cwd=$(pwd)
cwd="${cwd/#\/c\/Users\/$USER/~}"
project=$(basename "$cwd")
git_branch=$(GIT_OPTIONAL_LOCKS=0 git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null)

branch_part=""
[ -n "$git_branch" ] && branch_part=" ${grey}|${reset} 🌿 ${git_branch}"

# --- Context window ---
used_pct=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
win_size=$(echo "$input" | jq -r '.context_window.context_window_size // 0')
total_in=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
total_out=$(echo "$input" | jq -r '.context_window.total_output_tokens // 0')
used_tok=$(echo "$total_in $total_out" | awk '{print int($1+$2)}')

# --- I/O tokens ---
tokens_str="${grey}I/O ${reset}$(format_k $total_in)/$(format_k $total_out)"

# --- Context bar ---
if [ -n "$used_pct" ]; then
    ctx_color=$(bar_color "$used_pct")
    ctx_bar=$(make_bar "$used_pct" "$ctx_color")
    ctx_pct="${ctx_color}${used_pct}%${reset}"
else
    ctx_color="$green"
    ctx_bar="${grey}$(printf '░%.0s' {1..10})${reset}"
    ctx_pct="--"
fi
ctx_str="${ctx_bar} ${ctx_pct}  ${grey}$(format_k $used_tok)/$(format_k $win_size)${reset}"

# --- Cost ---
cost_val=$(echo "$input" | jq -r '.cost.total_cost_usd // 0')
cost=$(echo "$cost_val" | awk "{printf \"${yellow}\$%.3f${reset}\", \$1}")

# --- API duration ---
api_ms=$(echo "$input" | jq -r '.cost.total_api_duration_ms // 0')
api_duration=$(format_sec "$api_ms")

# --- Usage limits (cached, same logic as PS1) ---
usage_str=""
cache_path="$HOME/.claude/.usage-cache.json"
creds_path="$HOME/.claude/.credentials.json"
if [ -f "$creds_path" ]; then
    token=$(jq -r '.claudeAiOauth.accessToken // empty' "$creds_path" 2>/dev/null)
    if [ -n "$token" ]; then
        cached=0
        if [ -f "$cache_path" ]; then
            cache_sd=$(jq -r '.sd // empty' "$cache_path" 2>/dev/null)
            cache_ts=$(jq -r '.ts // empty' "$cache_path" 2>/dev/null)
            if [ -n "$cache_ts" ]; then
                ttl=60
                [ "$cache_sd" = "-1" ] && ttl=300
                age=$(( $(date +%s) - $(date -d "$cache_ts" +%s 2>/dev/null || date -j -f "%Y-%m-%dT%H:%M:%S" "${cache_ts%%.*}" +%s 2>/dev/null || echo 0) ))
                [ "$age" -lt "$ttl" ] && cached=1
            fi
        fi
        if [ "$cached" = "0" ]; then
            response=$(curl -s --max-time 3 \
                -H "Authorization: Bearer $token" \
                -H "anthropic-beta: oauth-2025-04-20" \
                "https://api.anthropic.com/api/oauth/usage" 2>/dev/null)
            if [ -n "$response" ]; then
                sd=$(echo "$response" | jq -r '.seven_day.utilization // -1' | awk '{print int($1)}')
                fh=$(echo "$response" | jq -r '.five_hour.utilization // -1' | awk '{print int($1)}')
            else
                sd=-1; fh=-1
            fi
            printf '{"ts":"%s","sd":%d,"fh":%d}' "$(date -u +%Y-%m-%dT%H:%M:%S)" "$sd" "$fh" > "$cache_path"
        else
            sd=$(jq -r '.sd' "$cache_path")
            fh=$(jq -r '.fh' "$cache_path")
        fi
        if [ "$sd" -ge 0 ] 2>/dev/null; then
            sd_c=$(bar_color "$sd")
            fh_c=$(bar_color "$fh")
            fh_bar=$(make_bar "$fh" "$fh_c")
            usage_str="${grey}7d:${reset}${sd_c}${sd}%${reset} ${grey}5h:${reset}${fh_bar}${fh_c}${fh}%${reset}"
        fi
    fi
fi

# --- Output ---
sep=" ${grey}|${reset} "
line1="${green}[${model}]${reset} 📁 ${project}${branch_part}"
line2="  ${usage_str}${sep}${tokens_str}${sep}${ctx_str}${sep}${cost}${sep}⏱ ${api_duration}"

printf "%s\n%s" "$line1" "$line2"

#!/usr/bin/env bash
# Claude Code status line script
# Shows: model, token usage, cost estimate, git branch, working directory

input=$(cat)

# Model display name
model=$(echo "$input" | jq -r '.model.display_name // "Unknown model"')

# Context window usage
used_pct=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
total_in=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
total_out=$(echo "$input" | jq -r '.context_window.total_output_tokens // 0')

# Cost estimate (claude-sonnet-4: $3/MTok in, $15/MTok out — approximate)
cost=$(echo "$total_in $total_out" | awk '{printf "~$%.3f", ($1 * 3 + $2 * 15) / 1000000}')

# Token usage display
if [ -n "$used_pct" ]; then
  tokens_display="ctx: ${used_pct}%"
else
  tokens_display="ctx: --"
fi

# Working directory (from JSON, fallback to pwd)
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')
if [ -z "$cwd" ]; then
  cwd=$(pwd)
fi
# Shorten home directory
cwd="${cwd/#\/c\/Users\/salvo/~}"

# Git branch (skip optional lock to avoid blocking)
git_branch=$(GIT_OPTIONAL_LOCKS=0 git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null)
if [ -n "$git_branch" ]; then
  branch_display=" | $git_branch"
else
  branch_display=""
fi

printf "%s | %s | %s | %s%s" "$model" "$tokens_display" "$cost" "$cwd" "$branch_display"

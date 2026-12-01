#!/usr/bin/env bash
# PreToolUse (Bash): refuse git commits whose message has Claude attribution. A command that strips
# the trailer with grep -v or a sed delete is let through so existing history can still be cleaned.
set -euo pipefail

cmd=$(jq -r '.tool_input.command // ""')

shopt -s nocasematch
commit='git[[:space:]].*commit'
trailer='co-authored-by:[[:space:]]*claude|generated with \[?claude code|claude-session:'
stripping='grep[[:space:]]+(-[a-z]*v|--invert-match)|sed[[:space:]].*/[^/]*(co-authored-by|claude-session)[^/]*/d'

if [[ $cmd =~ $commit ]] && [[ $cmd =~ $trailer ]] && ! [[ $cmd =~ $stripping ]]; then
  jq -n '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: "Commit messages must not have Claude attribution (Co-Authored-By: Claude, Generated with Claude Code or Claude-Session), whatever earlier commits in git log show. Remove the line and commit again."
    }
  }'
fi

#!/bin/sh
# The snapshot is only written on a session's first start, so worktrees made before a
# compaction or resume still count as this session's.

set -eu

input=$(cat)
event=$(printf '%s' "$input" | jq -r .hook_event_name)
session=$(printf '%s' "$input" | jq -r .session_id)
cwd=$(printf '%s' "$input" | jq -r .cwd)

state_dir="$HOME/.claude/state/worktree-guard"
snapshot="$state_dir/$session"

list_worktrees() {
	git -C "$cwd" worktree list --porcelain 2>/dev/null |
		sed -n 's/^worktree //p' |
		grep '/\.claude/worktrees/' |
		sort || true
}

case "$event" in
SessionStart)
	mkdir -p "$state_dir"
	[ -e "$snapshot" ] || list_worktrees >"$snapshot"
	;;
Stop)
	[ -e "$snapshot" ] || exit 0
	[ "$(printf '%s' "$input" | jq -r '.stop_hook_active // false')" = true ] && exit 0

	leftover=$(list_worktrees | comm -13 "$snapshot" -)
	[ -n "$leftover" ] || exit 0

	{
		echo "worktree-guard: this session created worktrees that still exist:"
		printf '%s\n' "$leftover" | sed 's/^/  /'
		echo "Remove each one you're finished with (wt remove, or git worktree remove)."
		echo "If the user asked to keep one, say so in your reply and stop."
	} >&2
	exit 2
	;;
esac

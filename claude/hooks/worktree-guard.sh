#!/bin/sh
# Other sessions share the repo, so only worktrees appearing during this session's tool calls count.
# Stop fires every turn, even while background agents use a worktree, so each is reported once.

set -eu

input=$(cat)
field() { printf '%s' "$input" | jq -r "$1"; }

event=$(field .hook_event_name)
dir="$HOME/.claude/state/worktree-guard/sessions/$(field .session_id)"
created="$dir/created"
reported="$dir/reported"

list_worktrees() {
	git -C "$1" worktree list --porcelain 2>/dev/null |
		sed -n 's/^worktree //p' |
		grep '/\.claude/worktrees/' |
		sort || true
}

case "$event" in
PreToolUse)
	mkdir -p "$dir"
	call="$dir/call.$(field .tool_use_id)"
	cwd=$(field .cwd)
	printf '%s\n' "$cwd" >"$call.cwd"
	list_worktrees "$cwd" >"$call.before"
	;;
PostToolUse)
	call="$dir/call.$(field .tool_use_id)"
	[ -e "$call.before" ] || exit 0
	# A cd inside the call can move the session to another repo.
	list_worktrees "$(cat "$call.cwd")" | comm -13 "$call.before" - >>"$created"
	rm -f "$call.before" "$call.cwd"
	;;
Stop)
	[ "$(field '.stop_hook_active // false')" = true ] && exit 0
	[ -s "$created" ] || exit 0
	touch "$reported"

	leftover=$(
		sort -u "$created" |
			while read -r path; do
				if [ -e "$path/.git" ]; then printf '%s\n' "$path"; fi
			done |
			comm -23 - "$reported"
	)
	[ -n "$leftover" ] || exit 0

	printf '%s\n' "$leftover" | sort -u - "$reported" -o "$reported"

	{
		echo "worktree-guard: this session created worktrees that still exist:"
		printf '%s\n' "$leftover" | sed 's/^/  /'
		echo "Remove each one you're finished with (wt remove, or git worktree remove)."
		echo "If one is still in use, or the user asked to keep it, say so in your reply and stop."
		echo "Each worktree is reported once per session."
	} >&2
	exit 2
	;;
esac

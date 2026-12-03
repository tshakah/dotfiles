#!/bin/sh
# PostToolUse on the Atlassian MCP tools: cuts each result down before the agent reads it.
# Statuses, issue types, priorities and similar lookups become their names, people keep
# their account id and display name, and URLs, links to the REST API and numeric ids of
# keyed objects go. Ids of everything else stay, since later calls need them (transitions,
# links, comments). Results that aren't JSON pass through unchanged.
#
# Claude Code saves a result over its size limit to a file before this hook runs, and
# hands the hook only a notice naming that file. The hook slims the file in place, and
# returns its contents inline when the slimmed result fits under the limit.

set -eu

limit=40000

slim='
  walk(
    if type == "object" and (.status | type) == "object" and (.status | has("statusCategory")) then
      .statusCategory = .status.statusCategory.name | .status = .status.name
    else . end
  )
  | walk(
    if type != "object" then .
    elif has("avatarUrls") then with_entries(select(.key | IN("accountId", "displayName", "key", "name")))
    elif has("avatarUrl") then {id, name}
    elif has("iconUrl") then
      if has("key") then {key, name} elif has("name") then .name else {id} end
    else
      del(.self, .expand, .colorName, .webUrl)
      | if has("key") and has("id") then del(.id) else . end
      | if .pageInfo.hasNextPage? == false then del(.pageInfo) else . end
    end
  )'

reply() {
	jq -n --arg out "$1" '{hookSpecificOutput: {hookEventName: "PostToolUse", updatedToolOutput: $out}}'
}

response=$(jq -r '.tool_response | strings')
[ -n "$response" ] || exit 0

if slimmed=$(printf '%s' "$response" | jq -c "$slim" 2>/dev/null); then
	reply "$slimmed"
	exit 0
fi

saved=$(printf '%s' "$response" | sed -n 's/.*Output has been saved to \(\/[^ ]*\.txt\)\..*/\1/p' | head -n 1)
[ -n "$saved" ] && [ -f "$saved" ] || exit 0
slimmed=$(jq -c "$slim" "$saved" 2>/dev/null) || exit 0
printf '%s' "$slimmed" >"$saved"
[ "${#slimmed}" -le "$limit" ] && reply "$slimmed"
exit 0

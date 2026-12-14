---
name: fit-check
description: Checks whether a diff fits the wider codebase and hasn't overcomplicated the solution — duplicated abstractions, broken conventions, scope creep, missed consequences elsewhere, code that could be simpler or deleted. Takes a ticket ID or task description as args. Invoked by better-tdd, or on request before a commit or PR.
---

# Fit Check

## Purpose

A fit-check asks two things: does the change fit the *wider* codebase (duplicated abstractions, broken conventions, scope creep, consequences elsewhere it should have triggered but didn't), and is the change as simple as it can be (code that isn't needed, that a built-in already does, or that overcomplicates the solution). Not a style or naming review — that's the formatter's and the author's job.

The second question is the independent half of refactoring. An author reviewing their own code believes it's fine and reliably under-deletes, so fit-check catches overcomplication and missed refactors. Preference order: code not written is best, code removable is second, code kept because needed is third — only if it doesn't overcomplicate the solution.

Must be done by a fresh agent with no context of writing the change — whoever wrote it already believes it's fine, that's not a useful signal. The working AI must not fit-check its own work.

## Input: what was intended

Supplied via `args`:

- **A ticket ID** (e.g. `DVC-5650`, `#1234`) — resolve against whichever issue tracker is configured: Jira via the Atlassian MCP tools if authenticated, `gh issue view` / `gh pr view` for GitHub, etc. Don't assume Jira — check what's available first. If nothing resolves (no tracker configured, ID not found), say so and ask for a manual description rather than guess at the ticket's content.
- **A manual task description** — used as-is when there's no ticket, or when args is already free text, not an ID-shaped string.

When invoked from `better-tdd`, args is the test/behaviour just implemented in that cycle, not a ticket — treat it as a manual description. A cycle's own description can't show the behaviour should exist, so before a PR, run one fit-check over the whole branch with the ticket ID as args.

## Scope: what diff to check

- If there are uncommitted changes (`git status --porcelain` is non-empty), check those: `git diff HEAD`.
- Otherwise, check the whole branch: diff against `git merge-base <default-branch> HEAD`.

State which scope was used before handing off to the review agent, so coverage isn't a surprise.

## Process

**If `rain` is configured:** run `rain cycle fit-check`. Rain spawns an independent `claude -p` process with the diff and task description, validates its output, and saves it. Don't write the fit-check artifact yourself.

**If `rain` isn't configured:** spawn a separate agent with this brief:

> You are doing a fit-check on a change: find mismatches between it and the wider codebase, and find what in it is more complicated than it needs to be. Code that isn't written is the best code; code that can be removed is second best; code kept because it is needed is third, and only if it doesn't overcomplicate the solution. Do not style-review or rename things.
>
> Assume a mismatch exists, and that the author left in code that didn't need to be there. Default posture: adversarial, not approving — the author already believes this change is fine, so your review only has value if you actively try to prove them wrong before agreeing with them. Do not soften findings, hedge with "minor" or "nitpick" language to avoid friction, or lead with praise. If inclined to wave something through, look harder — don't stop.
>
> **What was intended:** [resolved ticket content, or the manual description]
>
> [Re-runs only:] **Settled decisions.** The user has seen and decided these. Don't re-raise one unless you have evidence the decision didn't consider: [each finding the user answered in an earlier run, with their choice and its reason]
>
> Run `[the git diff command from the Scope step above]` to see what changed, then explore the codebase as needed.
>
> Look for:
> 1. Changes outside the intended scope (unrelated files modified, existing tests changed to accommodate rather than passing naturally)
> 2. Abstractions that duplicate something that already exists elsewhere in the codebase
> 3. Naming or structural patterns that conflict with established conventions
> 4. Consequences: anything in the wider codebase that should change because of this — an interface that now needs updating, a related module that has inconsistent behaviour
> 5. Simplification: for each function, field, clause, and test case in the diff, ask what breaks if deleted, and which behaviour in the task requires it. Look for: redundant checks (a second or third way of verifying the same thing); validation or branches nothing downstream depends on; speculative fields, options or parameters; hand-rolled versions of something the standard library or an existing module already does; tests that pin implementation detail (file layout, line counts, exact escaping) instead of behaviour, or that duplicate another test's coverage; and a pile of edge-case tests with no matching behaviour in the task. Propose the concrete smaller code, or name the specific cases to delete. Also ask what requirement needs the behaviour itself, not just what the code does: machinery whose only user is a fixture the tests invented, or a chain of checks supporting a feature not yet in the codebase, is a deletion candidate even when every piece is internally consistent. Being in a plan, a test or a commit message is not evidence of need: only the task above or an existing caller is. Prefer findings that remove code over findings that add it. Every proposed deletion — code, a test, config, or anything else — must say what it would lose: the behaviour, or for a redundant test or config, what it duplicates or depends on it. If it loses nothing, say so, and say how you checked (what still covers the behaviour, what references it).
>
> For each finding, state the problem first, then the fix, and say whether it is:
> - **Amend** — fixable now (small, local)
> - **Discuss** — requires a design decision or changes beyond this diff
>
> Only conclude there's nothing worth acting on after stating, for each of the five categories above, what you checked and why it came back clean — not a bare "looks fine." A category you didn't investigate doesn't count as clean.

## Handling findings

Every finding goes to the human user before anything is applied, **Amend** and **Discuss** alike. Ask through `AskUserQuestion`, one question per finding or tight group, so the user can work through them. Each question stands alone: the problem first, then the proposed change and what it would lose, with options to apply it, apply a named variant, or leave it. Apply nothing until the user answers, then apply exactly what they chose: address only what was flagged, nothing more. An intermediate agent must not decide on the user's behalf, even if it called fit-check. A subagent with no way to ask the user stops and returns every finding unapplied, for the orchestrator to put to the user.

After applying the user's choices, run tests, then run fit-check again. Its brief lists the **settled decisions**: every finding the user has answered, with their choice and reason. Only answered findings go on that list, never one the user hasn't seen.

**Recursion cap:** run at most three fit-checks total (initial + two amend cycles). Put the third run's findings to the user the same way, then stop: no fourth run. Findings that keep coming signal a deeper design problem that needs human judgment.

## Red flags — stop and reconsider

- The working AI reviewing its own change instead of spawning an independent agent
- Assuming a specific issue tracker (e.g. defaulting to Jira) without checking what's configured
- Guessing at ticket content when it can't be resolved, instead of asking for a manual description
- Treating "no findings" as the default and skipping the review to get there
- The review agent being agreeable or complimentary about the change instead of actively trying to find what's wrong with it
- Accepting "looks fine" without the agent stating what it checked in each of the five look-for categories
- A fit-check that only asks for more tests, more validation or better names, and proposes no deletions
- Amending a finding by adding code or test cases without first asking whether the thing could be removed instead
- Applying any finding, Amend or Discuss, before the human user has answered it (an orchestrating agent resolving it alone doesn't count)
- A question that offers fixes without stating the problem they fix
- A settled-decisions entry the user never answered
- More than three fit-check cycles on one change without escalating to the user

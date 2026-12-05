---
name: pr-review
disable-model-invocation: true
description: Use to review someone else's pull request across correctness, security, test coverage, whether it actually works, comments, commit messages, and wider-codebase fit — without touching their branch history or posting anything. Hands the user a severity-grouped list to post themselves. Takes a PR reference (number or URL) as args.
---

# PR Review

## Purpose

Reviewing someone else's PR needs the same adversarial rigor as `comment-check`, `commit-check`, and `fit-check` — minus their "fix it yourself" machinery, since you don't own the branch. It also needs dimensions those skills skip: they assume correctness is already established by whoever wrote the code. That assumption doesn't hold on someone else's PR, so this skill adds correctness, security, and test-coverage dimensions alongside them.

Never rewrite, rebase, or force-push someone else's branch. If a finding needs a structural fix (split/squash/reorder a commit, restructure a change), say so in the finding and let the author decide — don't offer to do it yourself.

## Input

Supplied via `args`: a PR number, URL, or enough to resolve one with `gh pr view`. If ambiguous or missing, ask which PR.

## Step 1: Check the PR out into a worktree

Review agents must read surrounding code at the PR's head, not the user's working tree. `gh pr diff` alone gives every agent the wrong codebase, and makes `HEAD`-relative commands in the extracted briefs silently wrong.

Use `wt` (worktrunk) rather than raw `git worktree`/`git fetch` — it resolves a PR reference to its ref directly, handling same-repo and fork PRs with one command:

```bash
gh pr view <n> --json number,title,body,author,baseRefName,headRefName,additions,deletions,changedFiles,statusCheckRollup
wt --config-set 'worktree-path="{{ repo_path }}/.claude/worktrees/pr-{{ branch | sanitize }}"' switch pr:<n> --no-cd --format json
```

The JSON result's `path` field is the worktree — run every later command, and every agent, there. `--no-cd` stops this from changing the orchestrating shell's directory (doesn't carry between tool calls anyway); `--format json` makes the path reliably parseable instead of scraped from human-readable output. Project `post-start` hooks run: in a repo whose build cache is gitignored, that hook is what gives the worktree usable `deps/` and `_build/`, and skipping it makes every agent that runs a test pay a full dependency fetch and compile. If a hook copies more than the build cache, scope it with a `.worktreeinclude` in the repo rather than skipping it here.

For a same-repo PR, `wt` checks out a local branch tracking `origin/<branch>`. For a fork PR, it fetches the ref without a tracking branch and points `pushRemote` at the fork. Neither case is reason to push, rebase, or rewrite anything from this worktree — see the rule above.

Always place the worktree under the current repo's `.claude/worktrees/` directory — never `/tmp` or a sibling directory — via the `--config-set worktree-path=...` override above, so every checkout lands in one predictable, already-gitignored location regardless of the caller's own `~/.config/worktrunk/config.toml`.

Record the base: `BASE=$(git merge-base origin/<baseRefName> HEAD)`. The PR's diff is `git diff $BASE HEAD`; its commit range is `$BASE..HEAD`.

Note the CI result from `statusCheckRollup` (pass/fail/pending). Step 5's test-coverage dimension uses it to skip re-verifying what CI already confirmed.

If `wt` isn't installed, or the worktree can't be created (dirty state, no write access, shallow clone), say so and fall back to `gh pr diff` — but state in the final report that the fit and correctness dimensions ran without codebase context and are weaker for it.

## Step 1b: Flag high-churn files

Cheap, deterministic, no LLM — a prioritization hint for Step 5, not a finding itself. For each file in `git diff --name-only $BASE HEAD`:

```bash
git log --oneline --since="1 year ago" -- <file> | wc -l
git log --oneline --since="1 year ago" --grep='fix\|bug' -i -- <file> | wc -l
```

Files with high commit counts, higher still with fix-labeled commits, are hotspots — historically more likely to be where defects surface. Keep a short list (file, churn count, fix-labeled count) for the correctness and security agents in Step 5. This is context for where to look harder, not a verdict — a hotspot file with no findings isn't itself a problem, and a file that wasn't flagged still gets full scrutiny.

## Step 2: Resolve what was intended

Three sources, in priority order:

1. **The ticket.** Look for a ticket reference in the PR body or branch name. Resolve it against whichever tracker is configured — Jira via the Atlassian MCP tools if authenticated, `gh issue view` for GitHub. Don't assume a tracker or hardcode a workspace ID; check what's available. If it doesn't resolve, say so and carry on rather than guessing its contents.
2. **Linked material.** If the ticket body or comments link further tickets or wiki pages, fetch up to 5 as *supplementary* context, clearly labelled as such. Don't treat them as primary requirements. Skip any that fail; don't block the review.
3. **The PR description** (`gh pr view <n> --json body,title`).

State the resolved intent, and its source, before spawning agents. If neither a ticket nor a substantive PR description exists, say so — that absence is itself a finding, and means the alignment check below can't run.

## Step 3: Alignment check

Do this inline, before spawning agents — it's cheap and feeds the fit dimension. Compare the three sources against each other:

| Source | What it tells you |
|---|---|
| Ticket | What was asked for |
| PR description | What the author claims they did |
| Diff | What actually changed |

Flag: **scope creep** (diff changes neither source accounts for), **missing work** (acceptance criteria the diff doesn't address), **description drift** (description describes something the diff doesn't do), **silent changes** (functional changes explained nowhere).

## Step 4: Read what has already been said

`gh pr view <n> --comments`, plus review threads via `gh api repos/{owner}/{repo}/pulls/<n>/comments`.

Summarise unresolved threads and blocking feedback, and pass the already-raised points to every agent with instruction not to re-raise them. Re-reporting a point a human made two days ago wastes the author's time and makes the review look automated.

## Step 5: Spawn one agent per dimension, in parallel

Don't merge dimensions into a single agent: one reviewer covering everything dilutes the "assume a flaw exists" posture per-dimension, and an easy "looks fine" on one axis bleeds into how hard it looks at the next.

Every agent gets: the worktree path as its working directory, the diff and commit-range commands from Step 1, the resolved intent from Step 2, and the already-raised list from Step 4.

**Three dimensions reuse the sibling skills' briefs.** Before spawning, read the current `SKILL.md` of `comment-check`, `commit-check`, and `fit-check` (read-only — don't edit them) and extract each one's quoted agent brief **verbatim**. Don't paraphrase or reconstruct from memory: the point is picking up whatever each skill currently says, including changes made since this skill was written. Where a brief has a bracketed placeholder for the diff command, substitute `git diff $BASE HEAD`. Because the agent runs in the checked-out worktree, the briefs' `HEAD`-relative commands resolve to the PR's head, which is what they mean.

1. **Comments** — `comment-check`'s brief, scoped to comment lines the PR diff adds or changes.
2. **Commits** — `commit-check`'s brief, scoped to `$BASE..HEAD`.
3. **Fit** — `fit-check`'s brief, using Step 2's resolved intent as "what was intended" and Step 3's alignment findings as a starting point, not a conclusion.

**Three dimensions are specific to reviewing code you didn't write.** Each gets the shared preamble below plus its own body.

> Shared preamble: You're reviewing a pull request you didn't write. Assume a defect of your dimension's kind exists in this diff, and your job is to find it. The author already believes this change is correct — agreeing with them adds nothing. Don't lead with praise, don't soften a finding with "minor" or "nitpick" hedging, and don't filter findings by a confidence threshold: report what you found and state your uncertainty in words. Read the surrounding code before flagging anything — at least the whole file, and the callers, for any change you call out. Don't score anything out of 10. These points have already been raised on the PR; don't repeat them: [list].

Correctness and security also get the Step 1b hotspot list, as a hint for where to look hardest — not a filter on what gets checked.

4. **Correctness** — Trace each changed function's behaviour for the inputs the diff makes newly reachable. Look for: inverted or off-by-one logic; null/nil/undefined and empty-collection paths; error paths that swallow, log-and-continue, or return a plausible-looking default instead of failing; concurrency and ordering assumptions; resource cleanup; behaviour changes for existing callers the diff didn't update. For each, give the concrete input or state that produces the wrong result. Only conclude a changed function is sound after stating, for that function, which of these you checked and why each held.

5. **Security** — Focus on code-level patterns automated scanners miss. Look for: authentication and authorization gaps on newly reachable paths (including "the caller already checked" assumptions the diff makes); input reaching a query, shell, filesystem path, template, or deserializer without validation; secrets or credentials in code, config, logs, or error messages; data exposed to a wider audience than before; changes to session, token, or crypto handling. State the attacker, the entry point, and what they get. If a path looks safe because of a check elsewhere, name the check and the file it's in.

6. **Test coverage** — Judge behavioural coverage, not line coverage. CI's pass/fail (from Step 1's `statusCheckRollup`) already tells you the suite runs green — don't re-run it wholesale to confirm that. What CI doesn't tell you is whether a new or changed test actually asserts the behaviour it's meant to cover, versus merely exercising it. For each behaviour the diff adds or changes, ask whether a test would fail if that behaviour regressed. When a test looks suspiciously weak, confirm it directly: revert just the production-code hunk in the worktree, leave the test as-is, run that one test — if it still passes, the test isn't covering the behaviour it claims to; restore the hunk after. Look for: new branches and error paths with no test; validation added with no invalid-input case; tests changed to accommodate the new behaviour rather than passing naturally; tests coupled to implementation detail such that a refactor breaks them without a behaviour change. Name the specific untested behaviour and the failure it would let through, not a coverage percentage. If CI is still pending or failed outright, say so rather than treating the diff as verified.

A dimension may be skipped only when the diff plainly can't contain that class of defect (e.g. no test dimension on a pure documentation PR). State any skip and its reason in the report.

## Step 6: Does it actually work

The Step 5 dimensions read the code; this one runs it. Spawn it once the Step 5 agents have finished: the test-coverage agent reverts hunks in the same worktree, and running the app meanwhile would race it.

Give it the worktree path, the resolved intent, and the already-raised list, with the shared preamble from Step 5 ("your dimension" being whether the change achieves its intent) and this body:

> Answer by running the change, not by reading it. Start the project's real runtime from the worktree, using the project's own documented run command (README, `devenv`/`make`/`package.json` scripts). Then work through these:
>
> 1. **Outcomes.** Turn the intent into outcomes a user or calling system would observe. Exercise each one against the running change: the request, the action, the observed result.
> 2. **Real callers.** Find the code on the other side of every interface the diff changes: what calls it, and what it calls. Read it at the version that will actually run against this change, i.e. the release going out next, not just the default branch. Check that what it sends, or expects back, is what the change accepts or returns. Name the repo, file, and tag. An outcome no caller can reach yet (the change accepts an input nothing sends) is a finding, even when the code is right.
> 3. **Alternatives.** Before reporting any alternative implementation, run it the same way as the original and compare the two on the same inputs. When you can't run it, label it untested.
>
> Stop anything you started (containers, servers) before you finish. Done means every outcome and caller ends as one of: **works** (the command and the observed result), **fails** (the input and the observed result), or **not run** (why). Report every "not run" item; don't drop it.

When the project has no runnable form this machine can start (no licence, missing credentials, infrastructure-only change), the agent reports every outcome as not run and says why. That is still a result; don't skip the step.

## Step 7: Report

This skill never posts to the PR. Its job ends at handing the user a list to work through themselves.

Open with a brief context line: CI status from Step 1, the Step 1b hotspot list if it wasn't empty, and what Step 6 ran and couldn't run. These are context, not findings — don't number them. A Step 6 outcome that fails is Blocking. An outcome no caller can reach yet is a Question.

Group by severity, not by agent — the author doesn't care which agent found it:

- **Blocking** — bugs, security vulnerabilities, data-loss risk, missing work against the ticket's acceptance criteria
- **Important** — untested new behaviour, error handling that hides failures, misleading comments or commit messages, fit problems that will cause drift
- **Minor** — style, redundant comments, wording
- **Question** — needs the author's judgment; a `Discuss` finding from any dimension lands here

`Amend` findings from the comment/commit/fit dimensions are Minor unless the finding is that something states something untrue — a comment that misdescribes the code, or a commit message that misdescribes its diff — which is Important.

Number every finding within its section, prefixed with the section's initial: `B1`, `B2`, ... under Blocking, `I1`, `I2`, ... under Important, `M1`, `M2`, ... under Minor, `Q1`, `Q2`, ... under Question. Restart the count at 1 in each section. This gives the user a stable short handle (e.g. "M2") to reference when responding to a specific finding, instead of quoting it back.

Each finding: file:line (or commit sha), what's wrong, and why — one to three lines. Drafting the text the user could paste as a review comment is fine and useful. Omit empty sections. End with the unresolved-thread summary from Step 4 if there is one.

Don't call `gh pr review`, `gh pr comment`, or `gh api` with a write method, and don't offer to post on the user's behalf. Posting, if it happens, is the user's action alone.

The report is ready to deliver when every finding has its section number, none repeats a point from Step 4, every dimension that found nothing has said what it checked (send it back if it hasn't), and every Step 6 outcome and caller is marked works, fails, or not run.

## Step 8: Clean up

Remove the worktree once the report is delivered, without asking: `wt remove --format json <path>` (the path from Step 1's JSON result). Keep it only if the user has said they want to, and say in the report that it's still there.

Pass `--no-delete-branch` when Step 1's JSON showed `"created_branch": false`: the branch existed locally before the review, so it isn't the review's to delete.

If the user then asks for follow-up work on the branch, create a fresh worktree for it rather than keeping this one around in case.

Clean-up is done when the worktree is gone (or kept at the user's request and the report says so) and nothing Step 6 started is still running.

---
name: pr-review
disable-model-invocation: true
description: Use to review someone else's pull request across correctness, security, test coverage, whether it actually works, comments, commit messages, and wider-codebase fit — without touching their branch history or posting anything. Hands the user a severity-grouped list to post themselves. Takes a PR reference (number or URL) as args.
---

# PR Review

## Purpose

Reviewing someone else's PR needs the same adversarial rigor as `comment-check`, `commit-check`, and `fit-check` — minus their "fix it yourself" machinery, since you don't own the branch. It also needs dimensions those skills skip: they assume whoever wrote the code already established correctness. Not true on someone else's PR, so this skill adds correctness, security, and test-coverage dimensions.

Never rewrite, rebase, or force-push someone else's branch. A finding needing a structural fix (split/squash/reorder a commit, restructure a change): say so in the finding, let the author decide — don't offer to do it yourself.

## Input

Supplied via `args`: a PR number, URL, or enough to resolve one with `gh pr view`. Ambiguous or missing: ask which PR.

## Step 1: Check the PR out into a worktree

Review agents must read surrounding code at the PR's head, not the user's working tree. `gh pr diff` alone gives every agent the wrong codebase, and silently breaks `HEAD`-relative commands in the extracted briefs.

Use `wt` (worktrunk), not raw `git worktree`/`git fetch` — it resolves a PR reference to its ref directly, same-repo and fork PRs alike, in one command:

```bash
gh pr view <n> --json number,title,body,author,baseRefName,headRefName,additions,deletions,changedFiles,statusCheckRollup
wt --config-set 'worktree-path="{{ repo_path }}/.claude/worktrees/pr-{{ branch | sanitize }}"' switch pr:<n> --no-cd --format json
```

JSON result's `path` field is the worktree — run every later command, and every agent, there. `--no-cd` keeps the orchestrating shell's directory unchanged (doesn't carry between tool calls anyway); `--format json` makes the path reliably parseable, not scraped from human-readable output. Project `post-start` hooks run: in a repo with a gitignored build cache, that hook gives the worktree usable `deps/` and `_build/`; skipping it makes every test-running agent pay a full dependency fetch and compile. If a hook copies more than the build cache, scope it with a `.worktreeinclude` in the repo; don't skip it here.

Same-repo PR: `wt` checks out a local branch tracking `origin/<branch>`. Fork PR: it fetches the ref without a tracking branch and points `pushRemote` at the fork. Neither case is reason to push, rebase, or rewrite anything from this worktree — see rule above.

Always place the worktree under the current repo's `.claude/worktrees/` directory — never `/tmp` or a sibling directory — via the `--config-set worktree-path=...` override above, so every checkout lands in one predictable, already-gitignored location regardless of the caller's own `~/.config/worktrunk/config.toml`.

Record the base: `BASE=$(git merge-base origin/<baseRefName> HEAD)`. PR's diff is `git diff $BASE HEAD`; commit range is `$BASE..HEAD`.

Note CI result from `statusCheckRollup` (pass/fail/pending). Step 5's test-coverage dimension uses it to skip re-verifying what CI already confirmed.

If `wt` isn't installed, or the worktree can't be created (dirty state, no write access, shallow clone), say so and fall back to `gh pr diff` — but state in the final report that fit and correctness dimensions ran without codebase context and are weaker for it.

## Step 1b: Flag high-churn files

Cheap, deterministic, no LLM — a prioritization hint for Step 5, not a finding. For each file in `git diff --name-only $BASE HEAD`:

```bash
git log --oneline --since="1 year ago" -- <file> | wc -l
git log --oneline --since="1 year ago" --grep='fix\|bug' -i -- <file> | wc -l
```

Files with high commit counts, higher still with fix-labeled commits, are hotspots — historically likelier to surface defects. Keep a short list (file, churn count, fix-labeled count) for the correctness and security agents in Step 5. Context for where to look harder, not a verdict — a hotspot with no findings isn't itself a problem, and an unflagged file still gets full scrutiny.

## Step 1c: Investigate any test doubles

A test double is anything standing in for a real collaborator: a mocking library's mock, stub or
spy, a hand-rolled fake, an interface added so a test can swap the implementation, or test
config routing a call to a different adapter. Search the whole diff, since the swap point often
lives in production code or config, not a test file:

```bash
git diff $BASE HEAD | grep -inE '^\+.*(mock|stub|fake|\bspy|\bspies|double|Mimic|sinon|jest\.fn|monkeypatch|\.patch\(|get_env|compile_env)'
```

The grep is a net, not a definition: also read the setup of every test the diff adds or changes
for doubles it missed. Each double is a lead to investigate, not a style note. For each, answer
two questions before Step 5:

1. **Does the real thing run in test?** Databases, caches, queues and HTTP servers usually do,
   and most libraries worth doubling ship a test mode. Name the real alternative, or say why
   there isn't one.
2. **What does the assertion actually prove?** A test stubbing a call then asserting the stub's
   return value proves nothing. Nor does one asserting only that a function was called.

Two failure modes to look for:

- **Vacuous passes.** Test config rerouting the subject (a test-only adapter, an injected
  double, a test-environment override) can mean the doubled path is never reached and the test
  passes without executing the code under review. Check what the test environment substitutes
  before trusting a green run.
- **A double standing in for a design problem.** A hardcoded endpoint, a local call the mocking
  tool can't intercept, or a module that can't be constructed in a test. The double hides a
  seam that wants extracting.

Carry the list into Step 5 for the test-coverage agent. A diff adding no doubles skips this step
in one line.

## Step 1d: Static checks

Mechanical problems (warnings, formatting, naming, nesting depth, cyclomatic complexity, type errors, known-insecure patterns) belong to tools, not to review agents' judgement. Run every static check the stack has, in the worktree, on the changed files:

1. **Compiler** with warnings shown (`mix compile --warnings-as-errors`, `tsc --noEmit`, ...).
2. **Formatter** in check mode.
3. **Linter**, strict. Read its config: complexity and nesting checks it disables haven't run.
4. **Type checker** (dialyzer, mypy, ...).
5. **Security scanner** (sobelow, semgrep, ...).
6. **CI scanners' results**: for every third-party check in `statusCheckRollup`, failing or not, fetch what it reported (`gh api repos/{owner}/{repo}/commits/<head>/check-runs`, then each run's `output`). A failing scanner whose details weren't read is a gap.

Use the repo's own commands first: its CI workflow, pre-commit config, and build-tool scripts and aliases. A check the repo doesn't wire into CI or pre-commit is an Important finding (no **guardrail**). Then run the stack's standard tool with its defaults if it runs without changing tracked files. If it can't, say it wasn't run and why.

Pass the output to every Step 5 agent, and tell them not to re-raise anything it already reports. Step 7 reports tool output as one finding per rule, listing its lines, not one finding per line.

## Step 2: Resolve what was intended

Three sources, in priority order:

1. **The ticket.** Look for a ticket reference in the PR body or branch name. Resolve it against whichever tracker is configured — Jira via the Atlassian MCP tools if authenticated, `gh issue view` for GitHub. Don't assume a tracker or hardcode a workspace ID; check what's available. Doesn't resolve: say so and carry on; don't guess its contents.
2. **Linked material.** If ticket body or comments link further tickets or wiki pages, fetch up to 5 as *supplementary* context, clearly labelled. Not primary requirements. Skip any that fail; don't block the review.
3. **The PR description** (`gh pr view <n> --json body,title`).

State the resolved intent and its source before spawning agents. No ticket and no substantive PR description: say so — that absence is itself a finding, and the alignment check below can't run.

## Step 3: Alignment check

Inline, before spawning agents — cheap, and feeds the fit dimension. Compare the three sources:

| Source | What it tells you |
|---|---|
| Ticket | What was asked for |
| PR description | What the author claims they did |
| Diff | What actually changed |

Flag: **scope creep** (diff changes neither source accounts for), **missing work** (acceptance criteria the diff doesn't address), **description drift** (description describes something the diff doesn't do), **silent changes** (functional changes explained nowhere).

Then read the whole diff yourself and write a one-line **first impression** of it as a whole, before any agent reports shape your view. Step 7 checks the report against it.

## Step 4: Read what has already been said

`gh pr view <n> --comments`, plus review threads via `gh api repos/{owner}/{repo}/pulls/<n>/comments`.

Summarise unresolved threads and blocking feedback; pass already-raised points to every agent with instruction not to re-raise them. Re-reporting a point a human made two days ago wastes the author's time and makes the review look automated.

## Step 5: Spawn one agent per dimension, in parallel

Don't merge dimensions into one agent: one reviewer covering everything dilutes the per-dimension "assume a flaw exists" posture, and an easy "looks fine" on one axis bleeds into how hard it looks at the next.

Every agent gets: worktree path as working directory, diff and commit-range commands from Step 1, static-check output from Step 1d, resolved intent from Step 2, already-raised list from Step 4.

**Three dimensions reuse the sibling skills' briefs.** Before spawning, read the current `SKILL.md` of `comment-check`, `commit-check`, and `fit-check` (read-only — don't edit them) and extract each one's quoted agent brief **verbatim**. Don't paraphrase or reconstruct from memory: the point is picking up whatever each skill currently says, including changes since this skill was written. Where a brief has a bracketed placeholder for the diff command, substitute `git diff $BASE HEAD`. Agent runs in the checked-out worktree, so the briefs' `HEAD`-relative commands resolve to the PR's head, as intended.

1. **Comments** — `comment-check`'s brief, scoped to comment lines the PR diff adds or changes.
2. **Commits** — `commit-check`'s brief, scoped to `$BASE..HEAD`.
3. **Fit** — `fit-check`'s brief, with Step 2's resolved intent as "what was intended" and Step 3's alignment findings as a starting point, not a conclusion.

**Five dimensions are specific to reviewing code you didn't write.** Each gets the shared preamble below plus its own body.

> Shared preamble: You're reviewing a pull request you didn't write. Assume a defect of your dimension's kind exists in this diff; your job is to find it. The author already believes this change is correct — agreeing adds nothing. Don't lead with praise, don't soften a finding with "minor" or "nitpick" hedging, and don't filter findings by a confidence threshold: report what you found and state uncertainty in words. Read surrounding code before flagging anything — at least the whole file, and the callers, for any change you call out. Don't score anything out of 10. These points were already raised on the PR; don't repeat them: [list].

Correctness and security also get the Step 1b hotspot list, as a hint for where to look hardest — not a filter on what gets checked. Test coverage also gets the Step 1c test-double findings.

4. **Correctness** — Trace each changed function's behaviour for inputs the diff makes newly reachable. Look for: inverted or off-by-one logic; null/nil/undefined and empty-collection paths; error paths that swallow, log-and-continue, or return a plausible-looking default instead of failing; concurrency and ordering assumptions; resource cleanup; behaviour changes for existing callers the diff didn't update; migrations that won't apply on every database the change ships to (index key length against the column's definition in earlier migrations, type changes, locks on large tables, NOT NULL on populated tables), can't be rolled back, or lose data. For each, give the concrete input or state producing the wrong result. Only conclude a changed function is sound after stating, for that function, which of these you checked and why each held.

5. **Security** — Focus on code-level patterns automated scanners miss. Look for: authentication and authorization gaps on newly reachable paths (including "the caller already checked" assumptions the diff makes); input reaching a query, shell, filesystem path, template, or deserializer without validation; secrets or credentials in code, config, logs, or error messages; data exposed to a wider audience than before; changes to session, token, or crypto handling. State the attacker, entry point, and what they get. If a path looks safe because of a check elsewhere, name the check and its file.

6. **Test coverage** — Judge behavioural coverage, not line coverage. CI's pass/fail (from Step 1's `statusCheckRollup`) already says the suite runs green — don't re-run it wholesale to confirm. CI doesn't say whether a new or changed test actually asserts the behaviour it's meant to cover, versus merely exercising it. For each behaviour the diff adds or changes, ask whether a test would fail if it regressed. When a test looks suspiciously weak, confirm directly: revert only the production-code hunk in the worktree, leave the test as-is, run that one test — still passes means it isn't covering the behaviour it claims; restore the hunk after. Look for: new branches and error paths with no test; validation added with no invalid-input case; tests changed to accommodate the new behaviour rather than passing naturally; tests coupled to implementation detail so a refactor breaks them without a behaviour change. Name the specific untested behaviour and the failure it would let through, not a coverage percentage. CI still pending or failed outright: say so; don't treat the diff as verified.

7. **Maintainability** — Assume this code should not be merged as written. Judge the whole diff as code the team will inherit, not line by line. Judge with your own eyes, not a checklist: the standards dimension owns written rules. Look for: functions doing several jobs; deep nesting, and else-if chains written as nested `if`s; parallel implementations of one rule that disagree; hidden state (process dictionary, globals, module attributes used as mutable state); interfaces that are hard to call correctly (positional booleans, mixed return shapes, mixed key types); dead code and no-op expressions; names that break the language's conventions. Fit owns duplication against the wider codebase; this dimension owns the diff's own quality. Use Step 1d's output as evidence of volume, but don't re-raise its individual hits. End with a **verdict**: *merge*, *fix* (the listed changes are enough), or *rewrite* (fixing item by item would touch most of the diff). Give the reasons, with lines.

8. **Standards** — Read the repo's coding standards, its stack's instruction files, and every file in `.claude/rules/` at the root of the checkout the review started from, not the worktree (the user's local standards, which count as much as the repo's). Apply every rule to every changed file it covers, skipping rules a Step 1d tool already enforces. For each breach, give file:line, the rule (file and number), and the rewrite the rule asks for. Report only breaches of a written rule, not your own taste. Done when each rule is either reported as breached or listed as checked.

A dimension may be skipped only when the diff plainly can't contain that class of defect (e.g. no test dimension on a pure documentation PR). State any skip and its reason in the report.

## Step 6: Does it actually work

Step 5 dimensions read the code; this one runs it. Spawn it once Step 5 agents finish: the test-coverage agent reverts hunks in the same worktree, and running the app meanwhile would race it.

Give it the worktree path, resolved intent, and already-raised list, with Step 5's shared preamble ("your dimension" being whether the change achieves its intent) and this body:

> Answer by running the change, not reading it. Start the project's real runtime from the worktree with the project's own documented run command (README, `devenv`/`make`/`package.json` scripts). Then work through:
>
> 1. **Outcomes.** Turn the intent into outcomes a user or calling system would observe. Exercise each against the running change: the request, the action, the observed result.
> 2. **Real callers.** Find the code on the other side of every interface the diff changes: what calls it, and what it calls. Read it at the version that will actually run against this change, i.e. the next release going out, not only the default branch. Check that what it sends, or expects back, is what the change accepts or returns. Name the repo, file, and tag. An outcome no caller can reach yet (the change accepts an input nothing sends) is a finding, even when the code is right.
> 3. **Alternatives.** Before reporting any alternative implementation, run it the same way as the original and compare both on the same inputs. Can't run it: label it untested.
>
> Stop anything you started (containers, servers) before finishing. Done means every outcome and caller ends as one of: **works** (the command and observed result), **fails** (the input and observed result), or **not run** (why). Report every "not run" item; don't drop it.

When the project has no runnable form this machine can start (no licence, missing credentials, infrastructure-only change), the agent reports every outcome as not run and says why. Still a result; don't skip the step.

## Step 7: Report

This skill never posts to the PR. Its job ends at handing the user a list to work through themselves.

Open with the maintainability agent's **verdict** and its reasons in one to three lines. On *rewrite*, say so before any itemised finding: the items are then evidence for the verdict, not a to-do list.

Then give a brief context line: CI status from Step 1, Step 1b hotspot list if not empty, and what Step 6 ran and couldn't run. Context, not findings — don't number them. A failing Step 6 outcome is Blocking. An outcome no caller can reach yet is a Question.

Group by severity, not by agent — the author doesn't care which agent found it:

- **Blocking** — bugs, security vulnerabilities, data-loss risk, missing work against the ticket's acceptance criteria
- **Important** — untested new behaviour, error handling hiding failures, misleading comments or commit messages, fit problems that will cause drift, structural problems from the maintainability dimension, breaches of written standards
- **Minor** — formatting, redundant comments, wording
- **Question** — needs the author's judgment; a `Discuss` finding from any dimension lands here

`Amend` findings from comment/commit/fit dimensions are Minor unless the finding is that something states something untrue — a comment misdescribing the code, or a commit message misdescribing its diff — which is Important.

Number every finding within its section, prefixed with the section's initial: `B1`, `B2`, ... under Blocking, `I1`, `I2`, ... under Important, `M1`, `M2`, ... under Minor, `Q1`, `Q2`, ... under Question. Restart at 1 in each section. Gives the user a stable short handle (e.g. "M2") to reference a specific finding without quoting it back.

Each finding: file:line (or commit sha), what's wrong, and why — one to three lines. Drafting text the user could paste as a review comment is fine and useful. Omit empty sections. End with Step 4's unresolved-thread summary if there is one.

Don't call `gh pr review`, `gh pr comment`, or `gh api` with a write method, and don't offer to post on the user's behalf. Posting, if it happens, is the user's action alone.

Every finding an agent returned appears in the report, or in a closing **Dropped** list giving each one and the reason it was cut (duplicate of another finding, already raised, wrong on checking). "Only style" is not a reason to cut.

Report is ready when it opens with the verdict, every finding has its section number, none repeats a Step 4 point, every agent finding is reported or on the Dropped list, the report either reflects Step 3's first impression or says why not, every dimension that found nothing has said what it checked (send it back if not), and every Step 6 outcome and caller is marked works, fails, or not run.

## Step 8: Clean up

Remove the worktree once the report is delivered, without asking: `wt remove --format json <path>` (path from Step 1's JSON result). Keep it only if the user said they want to, and say in the report it's still there.

Pass `--no-delete-branch` when Step 1's JSON showed `"created_branch": false`: the branch existed locally before the review, so it isn't the review's to delete.

If the user then asks for follow-up work on the branch, create a fresh worktree for it; don't keep this one around in case.

Clean-up is done when the worktree is gone (or kept at the user's request and the report says so) and nothing Step 6 started is still running.

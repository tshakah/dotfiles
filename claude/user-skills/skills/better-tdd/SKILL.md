---
name: better-tdd
description: Use when implementing any feature or bugfix, before writing implementation code.
---

# Test-Driven Development

## The Iron Law

```
NO PRODUCTION CODE WITHOUT A FAILING TEST FIRST
```

Think this situation is an exception? **Stop and ask**. Never decide alone to skip tests.

## Exceptions — Ask First

Before skipping TDD, say why it qualifies and ask the user. Common legitimate exceptions:
- Throwaway prototypes / exploratory code (but ask — "exploratory" is often overclaimed)
- Configuration files
- Generated code

"Exploratory" is not a blanket escape hatch. If uncertain, ask.

## Test Doubles — Forbidden Until The User Says Otherwise

```
NO TEST DOUBLE WITHOUT EXPLICIT PERMISSION, ASKED FOR AND GRANTED
```

A test double is anything standing in for a real collaborator: a mocking library's mock, stub or
spy (Mimic, Mox, `unittest.mock`, `jest.mock` and the like), a hand-rolled fake module, a
behaviour or interface added so a test can swap the implementation, or test config routing a
call to a different adapter. Rule binds subagent briefs too: a brief that permits a double is
the same violation.

Permission is per-case, not standing. Permission to double X is not permission to double Y.

**Reach for the real thing first.** Most dependencies run for real in test, and most libraries
worth doubling ship a test mode; HTTP clients, queues and caches usually do. Look for one, and
for an existing test helper driving the real path, before concluding anything is unreachable.

**When the tool can't intercept, that's a design signal.** A local call a mocking library can't
reach asks for a pure function, extracted and tested directly, not a bigger double. A hardcoded
endpoint or client blocking a real test is a production problem; fixing it is usually a smaller
change than the double.

**If it truly can't be reached, stop and ask.** User chooses between a double and an uncovered
gap stated plainly; an honest gap beats a test passing without proving anything.

Doubled tests fail silently: they assert a stub returned what it was told to return, or pass
vacuously because config routed the call elsewhere. A green run and a diff read don't catch it;
only reading how the test is *driven* does.

## The Cycle — One Behaviour at a Time

Never batch. Complete RUNG CHECK → RED → GREEN → REFACTOR → FIT-CHECK → COMMIT before writing the next test.

### RUNG CHECK — Before the Test

Two questions before any test is written, because once a test exists both answers are assumed yes:

1. **Does this need to exist?** Name the requirement, acceptance criterion, or existing caller needing it today. No answer: stop and say so; don't write a test for it. With a plan, its Needed-now field already decided this — don't re-litigate. Without one, decide here.
2. **Already in this codebase?** A helper, component, service, or pattern already doing this: point to it. No new test or code needed.

Only move to RED when the behaviour needs code that doesn't exist yet.

### RED — Write One Failing Test

Write the smallest test describing one behaviour. Name it clearly.

Run it. Confirm it fails **for the right reason** — missing function or wrong return value, not a compile error or typo. Passes immediately? Test is wrong; fix it.

**Before moving to GREEN, apply the test quality gate:**

Does the test assert what the system *does*, or only that it *moved*?

- Redirect tests must be followed by content assertions verifying the destination
- Presence/membership checks must verify the value, not only existence
- "Function was called" checks must verify the result it produced
- "No error occurred" is not a meaningful assertion on its own

Test asserting only surface signals is incomplete. Fix before proceeding.

### GREEN — Minimal Code

KISS, YAGNI, POLA. Write the simplest code that passes the test. Nothing more.

**Finding it, in order — take the first rung that fully passes the test:**
1. Standard library or platform feature? Use it, unless the project has its own equivalent.
2. An installed dependency? Use it — never add one for a few lines.
3. One line a reader gets at a glance? One line.
4. Otherwise: minimum code that works.

Never cut validation, error handling, security, or accessibility to stay on an earlier rung.

A rung taken with a known limitation gets a comment in this form: `shortcut: <the limit>, <when to upgrade>` — a record for whoever hits the limit later, not a substitute for the test. Invoke the `shortcut-debt` skill to harvest every one left in the repo into a report.

Before adding a second test, name the requirement or caller needing it today. A test whose only purpose is covering another case, testing a fixture the test made up, or guarding a feature that doesn't exist yet is not written.

- No extra features
- No edge cases the test doesn't cover
- No tidying, no generalising

Run the specific test, then all tests. Anything else breaks: fix it now.

### REFACTOR — Local Design

Refactor is where design happens. Not optional.

Read the **full module or file**, not only code just written. Look for:
- Duplication — in production code *and* tests
- Functions doing too much
- Naming that doesn't reveal intent
- Patterns across multiple functions suggesting an abstraction
- Private helpers worth extracting
- Structural fit within the module
- Control flow that could flatten — guard clauses over nested conditionals
- Complexity not earning its keep — cleverness where the boring version reads as clearly
- Mixed abstraction levels — one function juggling high-level intent and low-level detail in the same block
- Speculative generality — config, flags, or parameters serving no caller that exists yet
- Code and tests that could be deleted — for each function, field, clause and test case, ask what breaks if removed and which behaviour requires it. Unwritten code is best, removable code second, code kept because needed third, and only if it doesn't overcomplicate the solution. Redundant checks, validation nothing downstream uses, and tests pinning layout or duplicating other tests go.

Make targeted improvements. Run tests after each change — red means undo and try a smaller step. Don't change behaviour.

This is self-review: you already believe the code you wrote is fine — the exact condition FIT-CHECK routes around for codebase-wide concerns. REFACTOR gets no independent pass, so discipline comes from you. For each item above, state what you checked in the code just written and why it did or didn't apply — not a bare "no duplication" or "fits fine." A category not actually checked against the code doesn't count as clean, and "no refactoring needed" is not a one-line dismissal. Call this a **rubber-stamp**: REFACTOR in name only, nothing inspected.

Acting on a finding carries the same burden as declining to. Any extraction, helper, or new abstraction must name the specific test or duplication instance forcing it. Can't name one: don't make it.

If FIT-CHECK — the very next step — finds something REFACTOR should have caught (duplicated state, a convention the module establishes elsewhere, an isolation pattern broken by new mutable state), REFACTOR was rubber-stamped. Say so explicitly before continuing; don't only fix it and move on.

FIT-CHECK is briefed to find what you left in that didn't need to be there, adversarially. Assume it'll find something to delete or simplify, and look for that first. Every overcomplication or missed simplification it finds is a skipped refactor, reported that way. A refactor that cut nothing and never asked what could be cut was likely rubber-stamped too.

### FIT-CHECK — Wider Codebase

Local refactor sees only the file you're in, done by the one reviewer who believes the code is fine. Fit-check asks whether the implementation fits the broader codebase, and whether it's as simple as it can be.

Invoke the `fit-check` skill, passing this cycle's test/behaviour as its args (a manual description, not a ticket — e.g. "adds validation that patient IDs are UUIDs"). It spawns the independent review agent, scopes the diff, and classifies findings as **Amend** / **Discuss**.

**If fit-check returns findings:** follow the `fit-check` skill's Handling findings. Every finding, Amend and Discuss, goes to the user before anything is applied, and it caps at three runs.

### COMMIT — Lock In Green

**One commit per behaviour cycle.** It contains the failing test, the implementation passing it, the local refactor, and any fit-check amendments — all together, all green, one atomic commit. This is the unit of history.

- Never commit at RED. Failing tests don't enter history as standalone commits.
- Never split GREEN and REFACTOR into separate commits.
- Fit-check amendments are fixed in the working tree before committing — the commit is already clean.

**If `rain` is configured:** run `rain cycle commit`. Rain runs the full suite, stages cycle artifacts, and commits.

**If `rain` is not configured:** commit manually; message describes the behaviour, not the process.

### Repeat

Don't write the next test until fit-check is clean or the user has answered every finding.

### Plan Complete — Offer a Retro

When the last cycle of a plan's last task is committed, offer the user a retrospective: they start it by typing `/retro`. Offer once per plan, never after a single cycle or task, and not for work with no plan. A subagent given only some of a plan's tasks doesn't offer it; it reports its tasks done, and the agent holding the whole plan offers it once every task is complete.

## Per-Project Overrides

Check CLAUDE.md for:
- Project-specific exceptions (e.g. exploratory harnesses, workbench code)
- Test commands and file conventions
- Language-specific patterns

Project CLAUDE.md takes precedence over this skill for context-specific rules.

## Red Flags — Stop and Reconsider

- Writing a test for something already in the codebase, or that no requirement needs today
- A shortcut taken on a GREEN rung without its `shortcut:` comment
- Writing code before a test exists
- Test passes immediately without implementation
- Can't explain why the test failed
- Refactor step skipped or dismissed without justification
- Fit-check finds something in code the refactor step just declared clean — refactor was rubber-stamped, not performed
- Fit-check skipped or dismissed without running it
- Working AI writing its own fit-check artifact (self-reporting defeats the purpose)
- Test only asserts surface signals (redirect happened, element present, function called)
- Deciding to skip tests without asking
- Committing before fit-check is clean
- Committing at RED, or splitting one cycle's test/implementation/refactor into separate commits

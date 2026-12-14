---
name: reduce
disable-model-invocation: true
description: Compare a finished branch against the smallest change that would satisfy its ticket's actual intent, and list everything beyond it as a cut.
---

# Reduce

A branch built cycle by cycle only ever gets reviewed in slices, and every slice looks justified because the plan says so. Reduce asks once, of the whole branch: what is the smallest change that meets the actual intent, and what here goes beyond it?

## 1. Find the intent

`args` is a ticket ID or a task description. Resolve an ID as the `fit-check` skill's Input section says. No args, or an ID that doesn't resolve: ask for the ticket.

Then run Step 1 of the `better-plans` skill (`~/.claude/skills/better-plans/SKILL.md`) with the user, even if a plan already records an intent: the plan was written by the same agent as the code. Done when the user has confirmed the intent and answered every marked line. The reducer can't ask the user anything, so this happens here, before it is spawned.

## 2. Scope

Always the whole branch, plus anything uncommitted: `git diff $(git merge-base <default-branch> HEAD)`. Record `git diff --stat` for the same range.

## 3. Spawn the reducer

A fresh agent, never the one that wrote the branch: the author believes every line is needed. Brief:

> You are reducing a branch. Assume it is bigger than the task needs, and find out by how much.
>
> **The intent, confirmed by the user:** [intent]
>
> **Ticket lines the user kept:** [each, verbatim]
>
> **Evidence of need** is the intent, a kept line, or an existing caller outside this branch. Nothing else counts: not the rest of the ticket, and not a plan, test, commit message, PR description or code comment, which were written by the same author to justify the same code. Do not read plan files, commit messages or PR descriptions.
>
> **Step 1: sketch, before reading the diff.** Read the code the intent touches on the default branch (`git show <default-branch>:<path>`). Sketch the smallest complete change: for each piece, take the first rung that fully works.
> 1. Does it need to exist? If no evidence of need requires it, it isn't in the sketch.
> 2. Already in the codebase (a helper, component, pattern)? Use it.
> 3. Standard library or platform feature? Use it, unless the project has its own.
> 4. An installed dependency? Use it.
> 5. One line a reader gets at a glance? One line.
> 6. Otherwise, the minimum code that works.
>
> Smallest is not careless: the sketch still reaches every caller, test, fixture and config the change must touch, keeps validation at trust boundaries, error handling that prevents data loss, security and accessibility, and gets one test per non-trivial behaviour the intent needs. Write the sketch down (files, what changes in each, rough line count) before Step 2. It is done when the intent and every kept line map to a piece of it.
>
> **Step 2: compare.** Run `[diff command]`. Map every hunk to a piece of the sketch, or list it as **excess**. For each excess item give: the location, its line count, what it would lose if deleted, and any evidence of need you found. Excess with evidence means your sketch was wrong: fix the sketch and say so. Code doing what the sketch does in a bigger way is excess too: give the smaller form.
>
> Done when every hunk of the diff is either mapped to the sketch or listed. Report, in order: the sketch, sketch size against the actual diff stat, then excess ranked by lines saved. A branch that matches its sketch is a valid result: say so, and name the three hunks that came closest to being excess and why each stayed.

## 4. Put the cuts to the user

Every excess item goes to the user through `AskUserQuestion`, one question per item or tight group: what it is, its line count, what deleting it loses, with options to cut it, cut a named smaller form, or keep it. Apply nothing until answered, then apply exactly what was chosen and run the tests. One run; don't re-reduce unless asked.

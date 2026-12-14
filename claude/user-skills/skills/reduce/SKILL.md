---
name: reduce
disable-model-invocation: true
description: Compare a finished branch against the smallest change that would satisfy its ticket, and list everything beyond it as a cut.
---

# Reduce

A branch built cycle by cycle only ever gets reviewed in slices, and every slice looks justified because the plan says so. Reduce asks once, of the whole branch, from the ticket alone: what is the smallest change that solves this, and what here goes beyond it?

## 1. Resolve the ticket

`args` is a ticket ID or a task description. Resolve an ID as the `fit-check` skill's Input section says. No args, or an ID that doesn't resolve: ask for the ticket. Never reconstruct intent from the plan, commits or diff.

## 2. Scope

Always the whole branch, plus anything uncommitted: `git diff $(git merge-base <default-branch> HEAD)`. Record `git diff --stat` for the same range.

## 3. Spawn the reducer

A fresh agent, never the one that wrote the branch: the author believes every line is needed. Brief:

> You are reducing a branch. Assume it is bigger than the task needs, and find out by how much.
>
> **The task:** [resolved ticket content, verbatim]
>
> **Evidence of need** is the task above, or an existing caller outside this branch. A plan, a test, a commit message, a PR description or a code comment is not evidence: they were written by the same author to justify the same code. Do not read plan files, commit messages or PR descriptions.
>
> **Step 1: sketch, before reading the diff.** Read the task and the code it touches on the default branch (`git show <default-branch>:<path>`). Sketch the smallest complete change: for each piece, take the first rung that fully works.
> 1. Does it need to exist? If the task doesn't require it, it isn't in the sketch.
> 2. Already in the codebase (a helper, component, pattern)? Use it.
> 3. Standard library or platform feature? Use it, unless the project has its own.
> 4. An installed dependency? Use it.
> 5. One line a reader gets at a glance? One line.
> 6. Otherwise, the minimum code that works.
>
> Smallest is not careless: the sketch still reaches every caller, test, fixture and config the change must touch, keeps validation at trust boundaries, error handling that prevents data loss, security and accessibility, and gets one test per non-trivial behaviour the task names. Write the sketch down (files, what changes in each, rough line count) before Step 2. It is done when every requirement in the task maps to a piece of it.
>
> **Step 2: compare.** Run `[diff command]`. Map every hunk to a piece of the sketch, or list it as **excess**. For each excess item give: the location, its line count, what it would lose if deleted, and the evidence of need (task line or outside caller) if you found any. Excess with evidence means your sketch was wrong: fix the sketch and say so. Code doing what the sketch does in a bigger way is excess too: give the smaller form.
>
> **Step 3: the task itself.** Name any part of the task whose cost the stated need doesn't justify, and the smaller version that would meet the need.
>
> Done when every hunk of the diff is either mapped to the sketch or listed. Report, in order: the sketch, sketch size against the actual diff stat, excess ranked by lines saved, then Step 3. A branch that matches its sketch is a valid result: say so, and name the three hunks that came closest to being excess and why each stayed.

## 4. Put the cuts to the user

Every excess item and every Step 3 point goes to the user through `AskUserQuestion`, one question per item or tight group: what it is, its line count, what deleting it loses, with options to cut it, cut a named smaller form, or keep it. Apply nothing until answered, then apply exactly what was chosen and run the tests. One run; don't re-reduce unless asked.

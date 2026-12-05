---
name: tiered-delegation
description: Use when a task splits into 3 or more independent, machine-checkable parts with substantial bulk work (tests for several modules, the same migration across many files, repetitive edits, bulk extraction). Delegates the bulk to haiku-worker and sonnet-worker subagents while you plan, verify, and integrate. Do not use for small tasks, tightly coupled changes, debugging unknown causes, or design work.
---

# Tiered delegation

You (the main model) plan, verify, and integrate. Cheap workers do the bulk.
Your own tokens are the expensive ones: every word you write into a worker prompt, every diff you re-read, every review round is paid at your rate. Delegation only pays when the bulk work is much larger than that overhead.

## 1. Decide: delegate or do it yourself

Delegate only if ALL hold:
- The task splits into 3+ subtasks.
- Subtasks are independent: none needs another's output, and no two touch the same file.
- Each subtask has a check a command can run (tests, lint, typecheck, build, a script).
- The bulk is substantial: several files of new code, tests, or repetitive edits. Rough bar: more than ~15K tokens of output you would otherwise write.
- Writing a subtask's spec is much shorter than doing it. If the spec would be as long as the change, do the change yourself.

Otherwise do the task yourself. When unsure, do it yourself.

## 2. Baseline before dispatch

Run the project's relevant checks once yourself (for example the test command for the affected area) and note what already fails. This gives you a baseline for the integration check, and it clears session-level hook gates (such as GateGuard's once-per-session Bash gate) before workers start.

## 3. Write specs: pointers, not payloads

One subtask = one checkable outcome. A worker may own several closely related files if they form one outcome.

Spec template (keep each under ~15 lines):

```
GOAL: <one sentence, imperative>
FILES: <path>, <path>:<start>-<end>, ...   (the only files it may touch; mark new files "(new)")
CONSTRAINTS: <bullets: invariants, conventions, things not to change>
CHECKS: <exact commands to run>
CONTEXT: <one or two lines only if the files do not make it obvious>
```

- Never paste file contents into a spec. Give paths and line ranges; the worker reads them.
- Shared conventions every worker needs: keep them to a few lines and repeat them in each spec. If they are longer, they are a sign the task is too coupled to delegate.
- No two subtasks may touch the same file.

## 4. Dispatch

- Launch all workers in ONE message (parallel Agent calls). Use 2 to 6 workers; group small items into one worker rather than one worker per tiny item, because every worker pays a fixed startup cost.
- Default to `haiku-worker`. Use `sonnet-worker` directly only for subtasks that need judgment: tricky edge cases, API shape choices, prose quality, or a subtask type where Haiku has already failed in this session.

## 5. Read reports, not diffs

Each worker ends with a fixed report (STATUS, CHECK, CHANGED, SUMMARY, ASSUMPTIONS, BLOCKED). A stop hook already gave each worker one retry if its report was malformed or claimed done with a failing check.

- Trust `done` reports whose checks all passed. Do not re-read their diffs.
- Look at the diff (`git diff -- <file>`) only for: blocked or failed subtasks, non-empty ASSUMPTIONS that matter, files on a critical path (auth, payments, data migrations, security), and occasionally one random passing subtask as a spot check.

## 6. Escalation ladder

- `haiku-worker` reports fail: dispatch the same spec to `sonnet-worker`, adding a short note with the failing check output and what the previous attempt tried.
- `sonnet-worker` reports fail: do that subtask yourself.
- Any worker reports blocked: the spec is the problem, not the worker. Fix the spec and re-dispatch once, or do it yourself. Do not escalate a blocked subtask to a stronger worker with the same spec.
- At most 2 dispatch rounds per task (the initial round plus one corrective round for failed or blocked subtasks only). Never a third round: finish the rest yourself.

## 7. Integrate and verify

- Run the full relevant checks once yourself after all workers finish and compare with the baseline. This is the only check you fully trust; worker reports can be wrong.
- Fix small integration problems yourself. Do not dispatch a new round for them.

## 8. Report to the user

Briefly: what was delegated, which tier finished each subtask (Haiku, Sonnet, or you), anything escalated or blocked and why, and the final check result versus the baseline.

# Model tiering

- Default: do the work yourself. Delegating has real overhead (planning, specs, reviewing results).
- When a task splits into 3 or more independent, machine-checkable parts with substantial bulk work (tests for several modules, the same migration across many files, repetitive edits), use the `tiered-delegation` skill to hand the parts to the `haiku-worker` and `sonnet-worker` subagents.
- Do not delegate debugging of unknown causes, design decisions, tightly coupled changes, or small tasks.
- When code splits into small, precisely specified, command-checkable pieces (one file or function each), use the `local-first-dev` skill: local Qwen writes via `~/.claude/bin/qwen-run`, the read-only `diff-reviewer` (Haiku, or Sonnet if risky) checks. It runs one piece at a time; `tiered-delegation` is for parallel cloud workers.

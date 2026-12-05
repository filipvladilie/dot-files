---
name: local-first-dev
description: Use when implementing code that can be cut into small, precisely specified pieces (one file or function each) that a command can check, and you want the local Qwen 3.5 9B to write them for free while Haiku or Sonnet only check. Sequential, one piece at a time. Not for design, debugging unknown causes, security-sensitive code, vague specs, or tightly coupled changes. For parallel bulk work on cloud workers use tiered-delegation instead.
---

# Local-first development

You plan, write the specs and gates, and integrate. Local Qwen writes the code at no token cost. A reviewer checks it. Your tokens go to judgment, not typing.

| Role | Who | Does |
|------|-----|------|
| Orchestrator | you | decompose, specs, tests and gates, decisions, integration |
| Writer | local Qwen 3.5 9B via `~/.claude/bin/qwen-run` | implements one piece |
| Checker | `diff-reviewer` (Haiku; pass `model: "sonnet"` for risky changes) | read-only review against the spec |
| Fallback writer | `sonnet-worker` | takes a piece Qwen failed twice |

## 1. Decide

Use this only if ALL hold:
- A piece fits in one file or function, about 100 changed lines or fewer.
- You can state it in 15 lines or fewer: signature, rules, 2 or 3 input and output examples.
- A command checks it (test, typecheck, lint, script).
- Wall time is acceptable: a small piece takes 1 to 3 minutes and Qwen runs one at a time.

Otherwise do it yourself. If the spec would be as long as the code, write the code. Never send Qwen design decisions, debugging with an unknown cause, cross-file refactors, or security-sensitive code.

## 2. Preflight

- Qwen gets full shell access in the target directory with no permission prompts. Run it only where stray edits are recoverable: a git repo with a clean or committed tree, or a scratch directory. Note `git status --porcelain` first.
- Run the project's relevant checks once yourself for a baseline. This also clears any once-per-session Bash gate before delegating.
- `qwen-run` fails fast with exit 3 if Ollama is not reachable.

## 3. Write the gate and the spec

The gate comes first. If a test does not exist, write it yourself (or give it to `haiku-worker`) so a pass means something.

Qwen sees no conversation, so the spec is self-contained and short:

```
Create <file> (only this file) defining <signature>.
Rules: <numbered rules>.
Examples: <input> -> <output>, ...
Constraints: standard library only; do not modify <tests or other files>.
When done, reply with the single word: done
```

Paste signatures and examples; point to files for anything longer (Qwen can read them).

## 4. Run and gate

```
~/.claude/bin/qwen-run -C <dir> "<spec>"
```

Then run the gate yourself and confirm only the listed files changed (`git status --porcelain`, `git diff --stat`).

- Gate fails: rerun once with the failing output appended to the spec.
- Fails again, or exit 142 (300s limit hit): do not try Qwen a third time. Split the piece smaller, give it to `sonnet-worker`, or write it yourself.

## 5. Check

Dispatch `diff-reviewer` with the spec, the files, and the gate command. Use `model: "sonnet"` when the change touches more than 3 files, a public API or schema, auth, security, data, or concurrency, or when Haiku raised something it could not resolve.

Read the verdict. Decide which ISSUES are real. SPEC GAPS are yours to decide: settle the behavior, update the spec, and send a follow-up piece to Qwen if needed.

## 6. Integrate and report

Run the full relevant checks yourself and compare with the baseline. Report briefly: which pieces Qwen wrote, any retries or escalations, reviewer verdicts, and the final check result versus the baseline.

## Notes

- Measured 2026-12-05 on an 18 GB Mac: a small piece took about 80 seconds with the minimal prompt; the first call after idle also loads the model. Ollama keeps it loaded for 30 minutes.
- Only one 9B model fits in memory, so do not run Qwen pieces in parallel. Overlap instead: review piece A while Qwen writes piece B.
- When testing code that imports sibling modules, do not run Python with `-I`.

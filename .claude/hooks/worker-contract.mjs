#!/usr/bin/env node
// Report contract check for haiku-worker and sonnet-worker.
//
// Workers deliver their final report in one of two ways, and both are checked:
//  1. PreToolUse on SubagentHandback: validates tool_input.message. A bad report is
//     denied ONCE per worker (tracked by agent_id in a temp marker file); the next
//     attempt always passes, so a worker can never loop.
//  2. SubagentStop: validates last_assistant_message when the worker ends with plain
//     text. Blocked once; on the second stop Claude Code sets stop_hook_active and
//     this hook allows it.
//
// Fails open on any error or missing data: a broken hook must never trap a worker.
//
// Expected report:
//   STATUS: done | blocked
//   CHECK: <command> :: pass | fail     (one line per check, or "CHECK: none")
//   CHANGED: <path> +N/-M, ...          (or "CHANGED: none")
//   SUMMARY: <= 40 words
//   ASSUMPTIONS: none | <list>
//   BLOCKED: <reason>                    (only when STATUS is blocked)

import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const allow = () => process.exit(0);

function problemsFor(msg) {
  const lines = msg.split("\n").map((l) => l.trim().replace(/^[-*>\s`]+/, ""));
  const field = (key) =>
    lines
      .filter((l) => l.toUpperCase().startsWith(key + ":"))
      .map((l) => l.slice(key.length + 1).trim());

  const status = (field("STATUS")[0] || "").toLowerCase().replace(/[^a-z]/g, "");
  const checks = field("CHECK");
  const problems = [];

  if (status !== "done" && status !== "blocked") {
    problems.push("Missing or invalid STATUS line (STATUS: done | blocked).");
  }

  if (status === "done") {
    if (checks.length === 0) {
      problems.push("Missing CHECK lines. Run every check from the spec and report each one, or write CHECK: none.");
    }
    for (const check of checks) {
      if (check.toLowerCase() === "none") continue;
      const result = (check.split(/\s+/).pop() || "").toLowerCase().replace(/[^a-z]/g, "");
      if (result === "fail" || result === "failed") {
        problems.push(`Check failed: "${check}". Fix the code and re-run it, or set STATUS: blocked with the reason.`);
      } else if (result !== "pass" && result !== "passed") {
        problems.push(`Check line must end with pass or fail: "${check}".`);
      }
    }
    if (field("SUMMARY").length === 0) problems.push("Missing SUMMARY line.");
  }

  if (status === "blocked" && field("BLOCKED").length === 0) {
    problems.push("STATUS is blocked but there is no BLOCKED: <reason> line.");
  }

  return problems;
}

let input;
try {
  input = JSON.parse(readFileSync(0, "utf8"));
} catch {
  allow();
}
if (!input || typeof input !== "object") allow();

// Path 1: report delivered through the SubagentHandback tool.
if (input.hook_event_name === "PreToolUse") {
  if (input.tool_name !== "SubagentHandback") allow();
  const msg = input.tool_input && input.tool_input.message;
  if (typeof msg !== "string" || !msg.trim()) allow();

  const problems = problemsFor(msg);
  if (problems.length === 0) allow();

  const id = String(input.agent_id || "").replace(/[^A-Za-z0-9_-]/g, "");
  if (!id) allow(); // cannot guard against loops without an id: fail open
  const marker = join(tmpdir(), `worker-contract-${id}`);
  if (existsSync(marker)) allow(); // already denied once for this worker
  try {
    writeFileSync(marker, "");
  } catch {
    allow();
  }

  process.stdout.write(
    JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason:
          problems.join(" ") + " Fix the report (or the work) and call SubagentHandback again.",
      },
    })
  );
  process.exit(0);
}

// Path 2: worker ends its turn with plain text (SubagentStop, or Stop in frontmatter).
if (input.stop_hook_active) allow(); // already got its one retry

const msg = typeof input.last_assistant_message === "string" ? input.last_assistant_message : "";
if (!msg.trim()) allow(); // nothing to inspect: fail open

const problems = problemsFor(msg);
if (problems.length === 0) allow();

process.stdout.write(
  JSON.stringify({
    decision: "block",
    reason: problems.join(" ") + " Finish with the report format from your instructions.",
  })
);
process.exit(0);

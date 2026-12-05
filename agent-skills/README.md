# agent-skills

Skills for AI coding agents, kept in one place and switched on per project. No agent loads anything from this folder until a project refers to it.

This folder is deliberately outside `.claude/`. The setup step for `.claude/` copies its `skills/` into `~/.claude/skills/`, and every skill there loads in every project.

## Skills

| Skill | Use for |
|---|---|
| `animation-core` | Motion principles, decision matrix, performance and accessibility rules, and the verification checklist. Required by the three below. |
| `animation-ios` | SwiftUI, UIKit / Core Animation, SwiftUI Metal shaders, full Metal pipelines, Instruments profiling. |
| `animation-android` | Jetpack Compose, Views, AGSL shaders, API-level fallbacks, OpenGL ES / Vulkan, Macrobenchmark. |
| `animation-cross-platform` | Porting shaders between Metal, AGSL / SkSL, GLSL and WGSL; portable shader maths. |

Each skill is a folder under `skills/` with a `SKILL.md` and its own references and templates.

## Using a skill in a project

The examples assume the repository is cloned at `~/dot-files`. Adjust the path to wherever your clone is.

### 1. Link it (the agent then finds it by itself)

Run from the project's directory:

```sh
~/dot-files/agent-skills/link on                               # every skill
~/dot-files/agent-skills/link on animation-core animation-ios  # only these
~/dot-files/agent-skills/link status
~/dot-files/agent-skills/link off
```

- **`on`** creates symlinks in the project's `.claude/skills/` that point back here, so an edit or `git pull` in this repository reaches every linked project. It also adds the links to the project's `.git/info/exclude`, so they are never committed.
- **`off`** removes only links that point into this folder.
- **Moving the clone** breaks existing links; run `link on` again from the new location.

Always include `animation-core` when linking a platform skill: the others load it first.

Inside a Claude Code session, prefix the command with `!`. If the skills do not show up, restart the session.

### 2. Point at it (no links)

Name the path in a prompt or in the project's `CLAUDE.md`, and the agent reads it on demand:

```markdown
For animation work, read ~/dot-files/agent-skills/skills/animation-core/SKILL.md
and follow it. It says which platform skill to read next.
```

## Adding a skill

Create `skills/<name>/SKILL.md` with `name` and `description` frontmatter. The description should say when to use the skill, starting with "Use when". Put long reference material and templates in files next to it and link them from `SKILL.md`. The `link` script picks up any folder under `skills/` that contains a `SKILL.md`.

## What was checked

The code in the animation skills was compiled when it was written (December 2026): Metal shaders with Apple's Metal compiler, Swift against the iOS 27.1 SDK, AGSL with Skia's compiler, Kotlin against Compose 1.12.1. Each file says so, and says where something was written from memory instead. None of it was run on a phone.

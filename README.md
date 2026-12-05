# dot-files

My macOS setup for a keyboard-driven tiling desktop: AeroSpace manages windows, Sketchybar draws a status bar, Ghostty and tmux handle the terminal, and Neovim is the editor. Ghostty, tmux, Starship and Neovim share the Catppuccin Mocha palette.

## What's inside

| Tool | Role | Path in this repo |
|------|------|-------------------|
| [AeroSpace](https://github.com/nikitabobko/AeroSpace) | Tiling window manager | `.aerospace.toml` |
| [Sketchybar](https://github.com/FelixKratz/SketchyBar) | Status bar: AeroSpace workspaces, clock, volume, battery | `.config/sketchybar/` |
| [Ghostty](https://ghostty.org) | Terminal emulator | `.config/ghostty/config` |
| [tmux](https://github.com/tmux/tmux) | Terminal multiplexer | `.tmux.conf` |
| [Starship](https://starship.rs) | Shell prompt | `.config/starship.toml` |
| [Neovim](https://neovim.io) | Editor, plugins managed by lazy.nvim | `.config/nvim/` |
| [Claude Code](https://claude.com/claude-code) | User-level config: model tiering, worker agents, skills | `.claude/` |
| Agent skills | Claude Code skills that load only in projects you link them into | `agent-skills/` |

## Requirements

macOS with [Homebrew](https://brew.sh):

```sh
brew install tmux neovim fzf starship
brew install --cask ghostty font-hack-nerd-font
brew install --cask nikitabobko/tap/aerospace
brew tap FelixKratz/formulae && brew install sketchybar
```

- Sketchybar draws its icons with the Hack Nerd Font (`font-hack-nerd-font`).
- `fzf` is used by the `tmux-fzf` tmux plugin.
- Starship only draws the prompt once your shell loads it, for zsh by adding `eval "$(starship init zsh)"` to `~/.zshrc`. Its Go segment uses a Nerd Font glyph, so keep a Nerd Font in your terminal.
- Neovim 0.12 is the target: the LSP setup uses the native `vim.lsp.config` API (Neovim 0.11 or newer) and nvim-treesitter is on its `main` branch. `git` must be installed so lazy.nvim can bootstrap itself.
- nvim-treesitter's `main` branch needs the `tree-sitter` CLI to build parsers (for example `brew install tree-sitter-cli`).
- The config enables the language servers `lua_ls`, `gopls` and `sourcekit` (Swift, which ships with the Xcode toolchain); `mason.nvim` is set up for installing language servers.
- `none-ls` runs `stylua`, `prettier`, `erb_lint`, `rubocop`, `gofumpt` and `goimports_reviser` for formatting and linting. Install the ones for the languages you edit.

## Install

Clone the repo and symlink each config into place. Back up any existing config first, because `ln -s` will not overwrite.

```sh
git clone git@github.com:filipvladilie/dot-files.git ~/dot-files
mkdir -p ~/.config
ln -s ~/dot-files/.tmux.conf ~/.tmux.conf
ln -s ~/dot-files/.config/nvim ~/.config/nvim
ln -s ~/dot-files/.config/ghostty ~/.config/ghostty
ln -s ~/dot-files/.config/sketchybar ~/.config/sketchybar
ln -s ~/dot-files/.config/starship.toml ~/.config/starship.toml
ln -s ~/dot-files/.aerospace.toml ~/.aerospace.toml
```

The Claude Code files under `.claude/` are a copy of `~/.claude`, so they are not linked by the commands above; see Claude Code in the config reference.

Then, once per tool:

- **tmux:** install the plugin manager with `git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm`, start `tmux`, and press `Ctrl-a` then `I` to install the plugins.
- **Neovim:** start `nvim`. lazy.nvim installs itself and the plugins on first run, at the versions pinned in `lazy-lock.json`.
- **AeroSpace:** open it from Applications, and it starts Sketchybar itself. It does not start at login (`start-at-login = false`); set it to `true` if you want that. After editing the config, reload with `Alt-Shift-C`.
- **Sketchybar:** nothing to do, AeroSpace launches it. The plugin scripts in `.config/sketchybar/plugins/` are already executable.

## How the pieces fit together

- **Colors:** Ghostty's palette defines the Catppuccin Mocha colors. tmux only uses ANSI color names, so its look comes from the Ghostty palette. Starship carries its own `catppuccin_mocha` palette, and Neovim gets the same colors from the `catppuccin` plugin.
- **Moving between panes:** `Ctrl-h`, `Ctrl-j`, `Ctrl-k` and `Ctrl-l` move between Neovim splits and tmux panes. The tmux side is the `vim-tmux-navigator` plugin, the Neovim side is `nvim-tmux-navigation`.
- **Workspaces and the bar:** AeroSpace tells Sketchybar about every workspace change, and clicking a workspace in the bar switches to it.
- **Modifiers:** AeroSpace uses `Alt`, tmux uses `Ctrl-a` as its prefix, and the Neovim leader is `Space`.

## Config reference

What each config contains, section by section.

### AeroSpace

This config sets up the AeroSpace window manager with i3-style keys for focusing, moving, splitting and resizing windows and for switching workspaces.

Focus and move keys follow the home row shifted by one: `alt-j` left, `alt-k` down, `alt-l` up, `alt-semicolon` right.

| Binding | Action |
|---|---|
| `alt-enter` | Opens a new window in macOS Terminal (not Ghostty) using AppleScript. |
| `alt-j` | Focuses the window to the left, wrapping around the workspace. |
| `alt-k` | Focuses the window down, wrapping around the workspace. |
| `alt-l` | Focuses the window up, wrapping around the workspace. |
| `alt-semicolon` | Focuses the window to the right, wrapping around the workspace. |
| `alt-shift-j` | Moves the active window left. |
| `alt-shift-k` | Moves the active window down. |
| `alt-shift-l` | Moves the active window up. |
| `alt-shift-semicolon` | Moves the active window right. |
| `alt-h` | Splits the window horizontally. |
| `alt-v` | Splits the window vertically. |
| `alt-f` | Toggles fullscreen mode for the active window. |
| `alt-s` | Sets window layout to v_accordion (vertical accordion). |
| `alt-w` | Sets window layout to h_accordion (horizontal accordion). |
| `alt-e` | Cycles through window layout modes (tiles, horizontal, vertical). |
| `alt-shift-space` | Toggles between tiling and floating mode. |
| `alt-1` | Focuses workspace 1. |
| `alt-2` | Focuses workspace 2. |
| `alt-3` | Focuses workspace 3. |
| `alt-4` | Focuses workspace 4. |
| `alt-5` | Focuses workspace 5. |
| `alt-6` | Focuses workspace 6. |
| `alt-7` | Focuses workspace 7. |
| `alt-8` | Focuses workspace 8. |
| `alt-9` | Focuses workspace 9. |
| `alt-0` | Focuses workspace 10. |
| `alt-shift-1` | Moves the active window to workspace 1. |
| `alt-shift-2` | Moves the active window to workspace 2. |
| `alt-shift-3` | Moves the active window to workspace 3. |
| `alt-shift-4` | Moves the active window to workspace 4. |
| `alt-shift-5` | Moves the active window to workspace 5. |
| `alt-shift-6` | Moves the active window to workspace 6. |
| `alt-shift-7` | Moves the active window to workspace 7. |
| `alt-shift-8` | Moves the active window to workspace 8. |
| `alt-shift-9` | Moves the active window to workspace 9. |
| `alt-shift-0` | Moves the active window to workspace 10. |
| `alt-shift-c` | Reloads the configuration. |
| `alt-r` | Enters resize mode. |
| `h` | Decreases width by 50 during resize mode. |
| `j` | Increases height by 50 during resize mode. |
| `k` | Decreases height by 50 during resize mode. |
| `l` | Increases width by 50 during resize mode. |
| `enter` | Exits resize mode and returns to main mode. |
| `esc` | Exits resize mode and returns to main mode. |

**Notable settings**
- `enable-normalization-flatten-containers` - Disables normalization of containers by flattening them.
- `enable-normalization-opposite-orientation-for-nested-containers` - Disables opposite orientation for nested containers.
- `start-at-login = false` - AeroSpace does not start at login; set it to `true` to change that.
- `on-focused-monitor-changed` - Moves the mouse to the center of the newly focused monitor (`move-mouse monitor-lazy-center`).
- `after-startup-command` - Starts Sketchybar after AeroSpace starts (`exec-and-forget sketchybar`).
- `exec-on-workspace-change` - Runs a command to trigger Sketchybar when workspace changes.

### Sketchybar

A top bar (height 26, blurred translucent background) that shows the AeroSpace workspaces on the left and a clock, volume and battery on the right.

| Item | Side | Updates | Script |
|------|------|---------|--------|
| `space.$sid` (one per AeroSpace workspace) | left | on the `aerospace_workspace_change` event | `plugins/aerospace.sh` highlights the focused workspace |
| `clock` | right | every 10 seconds (`update_freq=10`) | `plugins/clock.sh` |
| `volume` | right | on the `volume_change` event | `plugins/volume.sh` picks an icon for the volume level |
| `battery` | right | every 120 seconds, and on `system_woke` and `power_source_change` | `plugins/battery.sh` reads `pmset` |

Clicking a workspace item runs `aerospace workspace $sid`, so the bar doubles as a workspace switcher.

**Notable settings**

- `sketchybar --bar position=top height=40 blur_radius=30 color=0x40000000`: bar position, blur and translucent background.
- `height=26`, `sticky=on` and `y_offset=0` in a second `--bar` call: this later call overrides the earlier `height=40`, so the bar is 26 high.
- `Hack Nerd Font`: the icon and label font (see Requirements).
- `plugins/front_app.sh` and `plugins/space.sh` are in the repo but not wired into `sketchybarrc` (the `front_app` block is commented out).
- `sketchybarrc` calls `aerospace list-workspaces`, so AeroSpace must be installed and on your `PATH`.

### Ghostty

This config only sets colors: the Catppuccin Mocha palette shared with Neovim. It defines no key bindings, fonts or other options.

**Notable settings**

- `background = 1e1e2e` and `foreground = cdd6f4`: the Mocha base and text colors.
- `cursor-color = f5e0dc` and `cursor-text = 1e1e2e`: cursor colors.
- `selection-background = 585b70` and `selection-foreground = cdd6f4`: selection colors.
- `palette = 0=#45475a` and `palette = 8=#585b70`: black and bright black, which tmux uses for status text and inactive pane borders.
- `palette = 1=#f38ba8`: red, which tmux uses for the bell.
- `palette = 3=#f9e2af`: yellow, which tmux uses for a zoomed window.
- `palette = 5=#f5c2e7`: magenta, which tmux uses for the active window and the active pane border.

### Starship

A two-sided prompt in the Catppuccin Mocha palette: the left side is only the directory and the prompt character, and everything else goes on the right.

**Notable settings**

- `format = """$directory$character"""`: the left prompt.
- `right_format = """$all"""`: all other modules, such as git and language versions, on the right.
- `palette = "catppuccin_mocha"`: uses the `[palettes.catppuccin_mocha]` table at the bottom of the file.
- `vicmd_symbol = "[N] >>>"`: shows `N` in the prompt when your shell is in vi normal mode.
- `add_newline = false`: no blank line before each prompt.
- `command_timeout = 1000`: modules may take up to 1000 ms.
- The `[git_branch]` and `[golang]` tables set only their own format strings.

### tmux

Prefix is `Ctrl-a`. The config adds vi-style pane movement, easy resizing, mouse support and a minimal status bar that shows only window numbers.

Bindings written `bind` or `bind-key` are pressed after the prefix (`Ctrl-a`, then the key). `bind -n` bindings work without the prefix.

| Binding | Action |
|---------|--------|
| `bind r` | Reload the configuration file |
| `bind I` | Run the TPM script that installs the plugins |
| `bind-key h` | Select pane to the left |
| `bind-key j` | Select pane down |
| `bind-key k` | Select pane up |
| `bind-key l` | Select pane to the right |
| `bind -n S-Left` | Resize pane left by 5 cells |
| `bind -n S-Right` | Resize pane right by 5 cells |
| `bind -n S-Down` | Resize pane down by 5 cells |
| `bind -n S-Up` | Resize pane up by 5 cells |

**Notable settings**

- `set -g prefix C-a`: the prefix key is Ctrl-a.
- `set -g base-index 1` and `set -g renumber-windows on`: windows start at 1 and are renumbered when one closes.
- `setw -g mode-keys vi`: vi keys in copy mode.
- `set -g mouse on`: mouse support.
- `set -g set-clipboard on`: use the system clipboard.
- `set -g status-position top`: status bar at the top. It shows only window numbers (`window-status-format`), and a zoomed window turns yellow.
- Plugins, installed with the plugin manager (see Install):
  - `set -g @plugin 'tmux-plugins/tpm'`: the plugin manager.
  - `set -g @plugin 'tmux-plugins/tmux-yank'`: copy to the system clipboard.
  - `set -g @plugin 'sainnhe/tmux-fzf'`: fzf menus for sessions, windows and panes.
  - `set -g @plugin 'wfxr/tmux-fzf-url'`: open URLs from the screen with fzf.
  - `set -g @plugin 'christoomey/vim-tmux-navigator'`: `Ctrl-h/j/k/l` moves between tmux panes and Neovim splits.

### Neovim core options and keymaps

This configuration sets up navigation keys, clipboard shortcuts, and text formatting options.

| Binding | Action |
|----------|----------|
| `<c-k>` | Move to window above |
| `<c-j>` | Move to window below |
| `<c-h>` | Move to window left |
| `<c-l>` | Move to window right |
| `<leader>h` | Clear search highlights |
| `<leader>y` | Yank to system clipboard |
| `<leader>Y` | Yank linewise to system clipboard |
| `<space><space>x` | Source current file |
| `<space>x` | Execute Lua command in normal mode |
| `v` + `<space>x` | Execute Lua command in visual mode |

**Notable settings**

- `expandtab` - Convert tabs to spaces for indentation
- `tabstop` - Set tab width to 2 characters
- `softtabstop` - Set soft tab stop to 2 characters
- `shiftwidth` - Set auto-indent shift width to 2
- `mapleader` - Set space as the leader key
- `background` - set to `light` (the colorscheme itself is `catppuccin-mocha`, a dark theme)
- `vim.opt.swapfile = false` - no swap files
- `vim.wo.relativenumber = true` and `vim.wo.number = true` - relative line numbers with the current line number shown

### Neovim plugins

Plugins are managed by `lazy.nvim` and pinned in `lazy-lock.json`. Each file in `lua/plugins/` configures one feature area.

| Plugin | What it gives you | Bindings |
|--------|-------------------|----------|
| `alpha-nvim` | Start screen (startify theme with a custom header) | none |
| `catppuccin` | The `catppuccin-mocha` colorscheme | none |
| `neo-tree.nvim` | File tree | `<C-n>` opens the file tree on the left, `<leader>bf` shows buffers in a floating window |
| `telescope.nvim` | Fuzzy finder; selection prompts use a dropdown (`telescope-ui-select.nvim`) | `<C-p>` find files, `<leader>fg` live grep, `<leader><leader>` recent files |
| `nvim-lspconfig` | Language servers `lua_ls`, `gopls` and `sourcekit` (`mason.nvim` is installed for managing servers; `sourcekit` comes with the Xcode toolchain) | `K` hover, `<leader>gd` definition, `<leader>gr` references, `<leader>ca` code action |
| `none-ls.nvim` | Formatting and linting with `stylua`, `prettier`, `erb_lint`, `rubocop`, `gofumpt` and `goimports_reviser` | `<leader>gf` format the buffer |
| `nvim-cmp` | Completion from the language server, snippets (`LuaSnip`) and words in the buffer | `<C-Space>` open completion, `<CR>` confirm, `<C-b>` and `<C-f>` scroll the docs, `<C-e>` abort |
| `nvim-treesitter` | Syntax highlighting and indentation; installs parsers for `lua`, `go`, `swift`, `ruby`, `javascript`, `typescript`, `html`, `css`, `json` and more | none |
| `mini.nvim` | `mini.statusline` and `mini.pairs` (auto-close brackets and quotes) | none |
| `nvim-tmux-navigation` | Move between Neovim splits and tmux panes | `<C-h>`, `<C-j>`, `<C-k>`, `<C-l>` |

### Claude Code

`.claude/` is a copy of the user-level Claude Code config in `~/.claude`. It is not linked, so copy it when you set up a new machine:

```sh
cp -R ~/dot-files/.claude/agents ~/dot-files/.claude/bin ~/dot-files/.claude/hooks ~/dot-files/.claude/skills ~/.claude/
```

Merge `.claude/CLAUDE.md` into your own `~/.claude/CLAUDE.md` by hand instead of copying it over, so you keep your existing instructions.

| File | What it does |
|------|--------------|
| `CLAUDE.md` | Model tiering rules: do the work yourself by default, and hand work to cheaper models only in the cases it lists |
| `agents/haiku-worker.md`, `agents/sonnet-worker.md` | Cloud workers for one self-contained, checkable subtask each |
| `agents/diff-reviewer.md` | Read-only reviewer for one finished change |
| `hooks/worker-contract.mjs` | Hook the two worker agents run (`node "$HOME/.claude/hooks/worker-contract.mjs"`), so it must sit in `~/.claude/hooks/` |
| `skills/tiered-delegation/` | Skill for handing parallel bulk work to the cloud workers |
| `skills/local-first-dev/` | Skill for having a local Qwen model write small pieces while a reviewer checks them |
| `bin/qwen-run` | Helper the `local-first-dev` skill calls to run the local model |

`qwen-run` also needs things this repo does not contain: the Pi coding agent, Ollama serving on port 11434, and the `qwen3.5:9b-pi` model (see the comment at the top of the script). Without them, `tiered-delegation` still works and `local-first-dev` does not.

### Agent skills

`agent-skills/` holds skills that should not load everywhere, such as the animation suite (`animation-core`, `animation-ios`, `animation-android`, `animation-cross-platform`). Do not copy them into `~/.claude/skills/`. Switch them on in one project at a time, from that project's directory:

```sh
~/dot-files/agent-skills/link on animation-core animation-ios
~/dot-files/agent-skills/link off
```

`link on` symlinks the skills into the project's `.claude/skills/` and keeps the links out of the project's git. See `agent-skills/README.md` for the details and for adding a skill.


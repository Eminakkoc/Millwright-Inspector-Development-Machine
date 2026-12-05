---
description: Turn express mode on or off for the active quest cycle, or show its state. Turning express on turns auto mode off. A switch made while a feature is active takes effect from the next todo item.
argument-hint: "[on | off]"
---

# mi-express

**Runtime bootstrap.** Every `$CLAUDE_PLUGIN_ROOT` reference below assumes a resolved plugin root; apply the canonical resolver (`docs/millwright-inspector-project.md` §8.14; reference implementation: `mi-continue.md` Step 1a) before the first Bash block if it is empty.

**Running blocks.** Run each fenced `bash` block with the Bash tool (never the PowerShell tool), as written, in one call. Don't wrap a block in `bash -c`, `sh -c`, `zsh -c` or `eval`: Claude Code can't check a wrapped script, so it may stop for permission, and an unattended session denies it. The blocks run the same in bash and zsh; if one fails on shell syntax, stop and report it as a plugin bug instead of working around it.

Toggles the cycle-wide `express-mode` switch stored at the top level of the active cycle's `progress.md`, next to auto mode's `auto-mode`. A cycle runs in exactly one mode — default, auto or express: turning express on turns auto off, `/mi-auto on` turns express off, and turning express off leaves default mode. Works between features (no active feature needed); refuses when there is no active quest cycle.

## Execution

1. Run, passing the argument through unchanged:

   ```bash
   arg="$ARGUMENTS"
   "$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" express-switch "$arg"
   ```

   The script checks the argument itself: trimmed of surrounding spaces it must be exactly `on`, `off` or empty. Empty shows the state (`express mode: on` / `express mode: off`, and while a feature is active, the mode that feature runs in). Anything else — another word, a different case, extra words — prints `usage: /mi-express [on|off]` and changes nothing.

2. Relay its output verbatim. On a non-zero exit, relay the error and stop. `on` prints `express mode ON` and then, every time — also when express was already on — the line "Express clears at each gate only while the plugin's `auto_clear` setting is on (the default); with it off, each gate stops for you." Clear gates follow that setting in express as in auto mode; the line never reads it, so it is true either way.

## When a switch takes effect

- **Between features** — from the next todo item started, like `/mi-auto`.
- **While a feature is active** — also from the next todo item. Each feature keeps the mode it started in (its pinned `feature-mode`), so the switch writes only the cycle switches and prints: `<mode> mode is on from the next todo item; <feature> finishes in <its mode> mode. Use /mi-abort-workflow to stop it now.` The same rule applies to `/mi-auto on|off`.

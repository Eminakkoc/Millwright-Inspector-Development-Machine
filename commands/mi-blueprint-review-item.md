---
description: Run a single-item review (v1.5) — thin wrapper around Phase A + B(single-item) + C(batch=1) + F + G of /mi-blueprint-review. Mode A edits the file; Mode B is stateless (prints to terminal). See docs/blueprint-review-token-reduction/plan.md.
---

# /mi-blueprint-review-item

**Runtime bootstrap.** Every `$CLAUDE_PLUGIN_ROOT` reference in this command's Bash blocks assumes a resolved plugin root; Claude Code does not inject the env var into Bash subshells. If it is empty in your shell, apply the canonical resolver (`docs/millwright-inspector-project.md` §8.14; reference implementation: `mi-continue.md` Step 1a) before the first Bash block: (1) inherited env var when it points at a working install, (2) `$PWD` when it is this plugin's source repo, (3) the `installPath` from `~/.claude/plugins/installed_plugins.json` — then export it, persist it to the per-cwd tempfile, and prepend the recovery one-liner to every subsequent Bash block. Refuse with an environmental diagnostic if none resolve.

**Running blocks.** Run each fenced `bash` block with the Bash tool (never the PowerShell tool), as written, in one call. Don't wrap a block in `bash -c`, `sh -c`, `zsh -c` or `eval`: Claude Code can't check a wrapped script, so it may stop for permission, and an unattended session denies it. The blocks run the same in bash and zsh; if one fails on shell syntax, stop and report it as a plugin bug instead of working around it.

**Delegation contract.** This command REQUIRES the sub-agents listed below; §8.13's main-read budget forbids main from doing their work itself. **Invoking `/mi-blueprint-review-item` IS the user requesting them** — Claude Code's default "do not call the Agent tool unless the user requested it" (and any stricter house rule layered on it) does not reach a sub-agent this command names at the step that names it, so spawn them without asking for extra confirmation. The default still holds everywhere else: never spawn a sub-agent that neither this command nor an `mi-*` command it auto-fires names, and never invent fan-out to parallelize a step main is supposed to run. If a named delegation genuinely cannot run (type unavailable, harness refusal), say so and stop — never silently do its work in main. Sub-agents: `blueprint-batch-reviewer` (Phase C with batch=1). Canonical rule: `docs/millwright-inspector-project.md` §8.15.

## Usage

```
/mi-blueprint-review-item <agent> <file-path>:<item-id> [--auto-iter N] [--reasoning-effort R]   # Mode A: file-anchored
/mi-blueprint-review-item <agent> <content>             [--auto-iter N] [--reasoning-effort R]   # Mode B: stateless
```

Also accepts the explicit form `--file <path> --item <id>` for paths containing colons.

Defaults: `--auto-iter 5`, `--reasoning-effort medium`.

## Preconditions

- The `codex` CLI installed and logged in, with the `exec` subcommand (`/mi-doctor`) — or the `claude` CLI when the review runs on Claude (see `/mi-blueprint-review` Step 1).
- (Mode A only) File exists and is writable.

## Execution

### Step 1 — Parse args + detect mode

```bash
set -euo pipefail
# The skill loader pastes the argument text as typed into this quoted heredoc,
# so the shell never parses it: a quote, backtick, $ or * in Mode B content
# stays literal. Never name the argument placeholder anywhere else in this
# block, comments included: the loader pastes there too. set -- then loads the
# words, split on whitespace. Read them braced (${1}) — the skill loader
# replaces an unbraced dollar-digit with an argument (0-based).
IFS= read -r -d '' raw_args <<'MI_ARGS_END' || true
$ARGUMENTS
MI_ARGS_END
set --
rest="$raw_args"
while :; do
  rest="${rest#"${rest%%[![:space:]]*}"}"
  [[ -n "$rest" ]] || break
  set -- "$@" "${rest%%[[:space:]]*}"
  rest="${rest#"${rest%%[[:space:]]*}"}"
done
# Mode B content: the text after the first word, verbatim, trimmed.
raw_content="${raw_args#"${raw_args%%[![:space:]]*}"}"
raw_content="${raw_content#"${1:-}"}"
raw_content="${raw_content#"${raw_content%%[![:space:]]*}"}"
raw_content="${raw_content%"${raw_content##*[![:space:]]}"}"
agent="${1:-}"
arg2="${2:-}"
auto_iter=5
reasoning_effort="medium"

[[ -n "$agent" && -n "$arg2" ]] || {
  echo "usage: /mi-blueprint-review-item <agent> <file>:<item-id> | <content> [--auto-iter N] [--reasoning-effort R]" >&2
  exit 64
}

# 1.10.0: exit 69 = codex unavailable — handle exactly as /mi-blueprint-review
# Step 1 "Codex unavailable" (ask: Claude or skip; save the choice).
agent="$("$CLAUDE_PLUGIN_ROOT/scripts/blueprint-review.sh" resolve-agent "$agent")" || exit $?
reviewer_cli="$("$CLAUDE_PLUGIN_ROOT/scripts/blueprint-review.sh" resolve-reviewer "$agent")" || exit 1
# Absolute path of scripts/codex-review.sh (headless `codex exec`, or `claude -p`
# with --backend claude); see /mi-blueprint-review Step 1 "Reviewer transport".

# Mode detection (identical to v1.2.x):
mode=""
file=""
item_id=""
content=""

if [[ "$arg2" == "--file" ]]; then
  file="${3:-}"
  [[ "${4:-}" == "--item" ]] || { echo "usage: --file <path> --item <id>" >&2; exit 64; }
  item_id="${5:-}"
  mode="file"
elif [[ "$arg2" == *":"* ]]; then
  file_candidate="${arg2%:*}"
  if [[ -f "$file_candidate" ]]; then
    file="$file_candidate"
    item_id="${arg2##*:}"
    mode="file"
  fi
fi

if [[ -z "$mode" ]]; then
  # Mode B: everything after the agent word is raw content, as typed.
  content="$raw_content"
  mode="content"
fi

# Parse --auto-iter / --reasoning-effort flags (anywhere in argv). $prev holds
# the flag before the current word, so "--auto-iter 3" takes the 3.
prev=""
for arg in "$@"; do
  case "$prev" in
    --auto-iter)        auto_iter="$arg" ;;
    --reasoning-effort) reasoning_effort="$arg" ;;
  esac
  case "$arg" in
    --auto-iter=*)        auto_iter="${arg#--auto-iter=}" ;;
    --reasoning-effort=*) reasoning_effort="${arg#--reasoning-effort=}" ;;
  esac
  prev="$arg"
done
case "$prev" in
  --auto-iter|--reasoning-effort) echo "error: $prev requires a value" >&2; exit 64 ;;
esac

[[ "$auto_iter" =~ ^[1-9][0-9]*$ ]] || { echo "error: --auto-iter must be positive integer" >&2; exit 64; }
[[ "$reasoning_effort" =~ ^(low|medium|high)$ ]] || { echo "error: --reasoning-effort must be low|medium|high" >&2; exit 64; }
```

### Step 2 — Mode A: Phase A + Phase B(single) + Phase C(batch=1) + Phase F + Phase G

**Phase A:** same logic as `/mi-blueprint-review` Step 2 (lazily init `review-history.md` if under `blueprints/current/`; build `history_summary` filtered to `[item_id]` plus file; build `file_metadata_brief`).

**Phase B (single-item enumerate):** render `templates/blueprint-reviewer-prompt-enumerate.md.tmpl` with no scope (return all items). Call `"$reviewer_cli" open --backend "$agent" --effort "$reasoning_effort"` with the rendered template as a quoted heredoc (single-shot; use `content`, discard `threadId`). Filter the returned JSON array to the entry matching `item_id`; abort with `"item <id> not found in file"` if absent. Run `scripts/blueprint-review.sh enumerate <file> <items.json>` to compute the canonical descriptor.

**Phase C (batch=1):** spawn `blueprint-batch-reviewer` with:

```
mode = file
batch_id = B1
items = [<single canonical descriptor>]
max_iterations = $auto_iter
agent = $agent
reviewer_cli = $reviewer_cli
reasoning_effort = $reasoning_effort
sub_agent_instance_id = T1
history_summary = (from A — scoped to [item_id])
file_metadata_brief = (from A)
lessons_block = ""    (always empty per spec §8.1.3)
```

Apply the returned `new_region` to disk via `Edit(old_string=original_region, new_string=new_region)` — rewrite tmp-ids T1-<n> to final F-NNN via `scripts/blueprint-review.sh alloc-final-id` before applying. On exact-match failure: re-enumerate this item; re-spawn (same shape as orchestrator's Phase C exact-match-failure path).

**Phase E:** run the scope-expansion gate for this item per `/mi-blueprint-review` Step 5.5 — collect its inline `scope-impact: expanding` blocks, walk the inspector through them one finding per reply (E.2–E.3), apply only what they approve, mark the declined ones `deferred`. Skip when there are none.

**Phase F:** persist findings (only this one item's worth) per `/mi-blueprint-review` Step 6.

**Phase G:** print summary. On `partial; reason: max-iter`: surface y/n re-loop prompt.

### Step 3 — Mode B: synthesized Phase A + Phase C(batch=1, mode=content) + Phase G

No disk file → no `review-history.md` → no Phase F. `history_summary = ""`; `file_metadata_brief = ""`; `lessons_block = ""`.

Spawn `blueprint-batch-reviewer` with:

```
mode = content
batch_id = B1
items = [{item_id: "(unnamed)", original_region: <content>}]
max_iterations = $auto_iter
agent = $agent
reviewer_cli = $reviewer_cli
reasoning_effort = $reasoning_effort
sub_agent_instance_id = T1
history_summary = ""
file_metadata_brief = ""
lessons_block = ""
```

Print the returned `new_region` to stdout (with any remaining `T1-<n>` REVIEW-FINDING blocks inline). No file write; no F-NNN rewrite (tmp-ids in Mode B output have no continuity with anything else).

## Notes

- Severity vocabulary is `blocker | critical | high | medium` (v1.6.8 — no `low`; the batch reviewer drops any `low` the reviewer emits). Findings also carry `scope-impact: clarifying | expanding` (v1.6.10) — the fixer auto-applies only `clarifying`, and Mode A gates `expanding` proposals through the inspector before applying. Per-item shipped-code regression is in scope for both modes. See `/mi-blueprint-review` Notes.
- **Mode B has no gate and no history** (stateless, prints to terminal): expanding findings are simply printed as `REVIEW-FINDING` blocks in the output for the inspector to judge by eye. Nothing is applied and nothing is recorded, so there is nothing to gate.
- All shared logic lives in the orchestrator (`commands/mi-blueprint-review.md`) and the batch reviewer sub-agent (`agents/blueprint-batch-reviewer.md`). This wrapper just builds a single-item batch and routes through Phases A / B / C / F / G.
- The `:item-id` separator is colon. Use `--file <path> --item <id>` for paths containing colons (rare on macOS, common on Windows).

## See also

- `commands/mi-blueprint-review.md` — full orchestrator (spawns batches in parallel waves).
- `docs/blueprint-review-token-reduction/plan.md` — design.

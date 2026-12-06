---
description: Launch brainstorming → writing-plans → executing-plans chain for the active feature. Stage 3 launcher — does NOT drive the chain.
---

# mi-plan-implementation

**Runtime bootstrap.** Every `$CLAUDE_PLUGIN_ROOT` reference in this command's Bash blocks assumes a resolved plugin root; Claude Code does not inject the env var into Bash subshells. If it is empty in your shell, apply the canonical resolver (`docs/millwright-inspector-project.md` §8.14; reference implementation: `mi-continue.md` Step 1a) before the first Bash block: (1) inherited env var when it points at a working install, (2) `$PWD` when it is this plugin's source repo, (3) the `installPath` from `~/.claude/plugins/installed_plugins.json` — then export it, persist it to the per-cwd tempfile, and prepend the recovery one-liner to every subsequent Bash block. Refuse with an environmental diagnostic if none resolve.

**Running blocks.** Run each fenced `bash` block with the Bash tool (never the PowerShell tool), as written, in one call. Don't wrap a block in `bash -c`, `sh -c`, `zsh -c` or `eval`: Claude Code can't check a wrapped script, so it may stop for permission, and an unattended session denies it. The blocks run the same in bash and zsh; if one fails on shell syntax, stop and report it as a plugin bug instead of working around it.

**Stage 3 launcher.** A pure launcher — primes the brainstorming skill with context, then returns control. The brainstorming → writing-plans → executing-plans / subagent-driven-development → finishing-a-development-branch chain runs as an isolated interactive session driven by the inspector. No mi-workflow commands are expected during the chain.

## Invocation

The millwright auto-invokes this command when the inspector types `/mi-continue` after the stage-2 hand-off message from `mi-apply-impact` (the Approve Handler in `commands/mi-continue.md` validates the blueprint files and chains into this command). The inspector does **not** type `/mi-plan-implementation` in the happy path.

The command remains manually invokable for recovery — for example after `/mi-abort-workflow` (to retry stage 3 without regenerating blueprints) or when `/mi-resume-workflow` recommends it explicitly.

Because stage 3 has several non-trivial side effects (todos → IMPLEMENTING, `base-commit` captured, planning-mode persisted, brainstorming chain launched OR direct implementation begun), the millwright must **never** auto-fire this command on a timer, heuristic, or inferred signal. The inspector's explicit `/mi-continue` at the stage-2 review gate (which the Approve Handler turns into this command's invocation) is mandatory.

## Preconditions

- Stage 2 is complete: `blueprints/current/requirements.md` and `config.md` exist, and so does `diagrams/` unless `"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get feature-mode` prints `express` (express mode draws no blueprint diagrams).
- `config.md`'s `## GIT BRANCH` section declares the primary feature branch (see Step 2 below — if empty, this command prompts before advancing).
- The inspector has reviewed the blueprint and typed `/mi-continue` (which auto-fires this command via the Approve Handler), or has typed the command manually for recovery.

## Execution

### Step 1 — Determine the active feature and check for re-entry

```bash
active_feature="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get-active)"
[[ -n "$active_feature" && "$active_feature" != "null" ]] || {
  echo "error: no active feature — run /mi-apply-impact first" >&2; exit 1; }

current_stage="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get current-stage)"
sub_flow="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get sub-flow)"
base_commit_persisted="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get base-commit 2>/dev/null || echo 'null')"
```

**Re-entry guard (Item 3 of the v11 plan).** If `current-stage == 3` and `sub-flow` is `chain-in-progress` or `resuming`, this is a re-entry into stage 3 (the chain was previously launched and the inspector is re-running this command for recovery). Validate `primer.md` and the planning-mode persistence; do NOT re-capture `base-commit` or `history-baseline-version`.

```bash
re_entry=0
if [[ "$current_stage" == "3" && ( "$sub_flow" == "chain-in-progress" || "$sub_flow" == "resuming" ) ]]; then
  re_entry=1
  echo "Re-entry into stage 3 detected (sub-flow=$sub_flow). Validating primer.md; preserving base-commit and history-baseline-version."
  # primer.md validation happens in Step 3.5; if missing/incomplete, regenerate.
  planning_mode_persisted="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get planning-mode 2>/dev/null || echo 'none')"
  base_commit_for_check="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get base-commit 2>/dev/null || echo '')"
  commit_count_since_base=0
  if [[ -n "$base_commit_for_check" && "$base_commit_for_check" != "null" ]]; then
    commit_count_since_base="$(git rev-list --count "$base_commit_for_check..HEAD" 2>/dev/null || echo 0)"
  fi
  # Skip the planning-mode prompt iff already persisted AND the chain produced commits.
  if [[ "$planning_mode_persisted" != "none" && "$commit_count_since_base" -gt 0 ]]; then
    skip_planning_prompt=1
    echo "planning-mode already persisted as '$planning_mode_persisted' and base-commit..HEAD has $commit_count_since_base commits — skipping planning-mode prompt on re-entry."
  fi
fi
```

**Legacy/partial stage-3 launch state.** If `active.current-stage == 2` but `base-commit != null`, the previous Step 3 wrote its state but did not advance. Do not recapture `base-commit` or `history-baseline-version`; finish the stage-3 launch by validating `primer.md` (regenerate via Step 3.5 if needed) and then advancing 2 → 3.

```bash
if [[ "$current_stage" == "2" && "$base_commit_persisted" != "null" && -n "$base_commit_persisted" ]]; then
  echo "Detected legacy/partial stage-3 launch state (current-stage=2 but base-commit=$base_commit_persisted). Skipping base-commit + baseline capture; will validate primer.md and advance 2 → 3."
  legacy_partial_launch=1
fi
```

**Pending catalog suggestions.** Skipped on stage-3 re-entry (`current-stage == 3`). Otherwise:

```bash
active_feature="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get-active)"
current_stage="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get current-stage)"
if [[ "$current_stage" != "3" && -n "$("$CLAUDE_PLUGIN_ROOT/scripts/skills.sh" suggestions "$active_feature")" ]]; then
  echo "Catalog skills are still waiting to be installed — run /mi-continue to finish the stage-2 gate first." >&2
  exit 1
fi
```

A missing `## Catalog suggestions` section (pre-1.11.0 `config.md`) counts as empty.

### Step 2 — Resolve and validate the primary branch from `config.md`

The feature branch lives in `config.md`'s `## GIT BRANCH` section (written at stage 2). Parse it, validate it, and persist to `progress.md`.

```bash
config_file="$data_root/workflow-stream/$active_feature/blueprints/current/config.md"
```

Resolve the data root once so the command honors `userConfig.data_root` / `MI_DATA_ROOT` overrides:

```bash
data_root="$("$CLAUDE_PLUGIN_ROOT/scripts/data-root.sh")"
```

**Extract the GIT BRANCH block.** Read lines from the `## GIT BRANCH` heading to the next `##` heading. Drop HTML comments (`<!-- ... -->`), drop blank lines, drop bullet points (`- ...`). Collect every remaining non-comment, non-empty line. Each such line is treated as a candidate branch name.

**Branch count gate:**

- **Zero candidates** — the section is empty. Prompt the inspector in chat with both paths:

  **Auto mode.** If `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on` succeeds, do not show the prompt below. Instead run `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" create-branch "$active_feature" "$config_file"` and relay its output line. On exit 3 (uncommitted changes) relay the line and stop — the inspector commits or stashes, then types `/mi-continue`. Express mode halts here the same way: this is a failed precondition, not one of express mode's pause points, and no express answer covers it. On any other non-zero exit, relay the error and stop. On exit 0 the new branch is checked out and written to `config.md`; continue to validation below. Otherwise show the prompt below unchanged.

  > "`config.md`'s `## GIT BRANCH` section is empty. I can't advance to brainstorming without the feature branch. Two options:
  >
  >   1. Tell me the branch here (e.g. `feat/pricing/webhook`) and I'll fill `config.md` for you.
  >   2. Edit `config.md` yourself — fill `## GIT BRANCH` with one bare line (no bullet, no quotes) — and re-run `/mi-plan-implementation`.
  >
  > Which one?"

  If the inspector provides a branch name inline, use `Edit` to write it into `config.md` between `## GIT BRANCH` and the next heading, then continue to validation below. If they choose option 2, halt and wait for them to re-invoke.

- **Exactly one candidate** — proceed to validation.

- **Two or more candidates** — in express mode, take the first; otherwise warn and stop.

  **Express mode.** When `"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get feature-mode` prints `express`, do not show the prompt below. The first candidate is the first line left after the filtering above. Rewrite the section to that single line with `Edit`, exactly as for an inspector reply naming one branch. Only once that `Edit` has succeeded — in a later step, never in the same batch of tool calls — record the answer, with the literal branch in place:

  ```bash
  "$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" answer "git branch" "<branch>" --cmd /mi-plan-implementation
  ```

  Then continue to validation below (the main/master refusal included). Check `feature-mode`, never `auto.sh is-on` — auto mode keeps the stop below. For any other value, warn and stop until the inspector narrows to one:

  > "`config.md`'s `## GIT BRANCH` section lists **N** branches:
  >
  >   - `<branch-1>`
  >   - `<branch-2>`
  >   - ...
  >
  > **One branch per feature.** The review pipeline (`/mi-review`, diff scope, base-commit, archival) assumes a single branch. If this feature genuinely needs coordinated work across multiple branches (e.g. a monorepo with separate frontend/backend branches), the plugin's model is to split it into two features — add one todo item per branch so each has its own review scope and audit trail. 
  >
  > Which single branch do you want me to use for this feature? Reply with the branch name, and I'll rewrite `## GIT BRANCH` in `config.md`. Or edit `config.md` yourself and re-run `/mi-plan-implementation`."

  Wait for the inspector's reply. If they name one branch, use `Edit` to rewrite the section to that single line (remove the others), then re-enter validation. If they edit and re-run, halt.

**Validation (once exactly one candidate is in hand).** Store it as `primary_branch`:

```bash
# Refuse main/master.
if [[ "$primary_branch" == "main" || "$primary_branch" == "master" ]]; then
  echo "error: '$primary_branch' is refused. Pick a feature branch, not the trunk." >&2
  exit 1
fi

# Assert HEAD matches.
current_branch="$(git rev-parse --abbrev-ref HEAD)"
if [[ "$current_branch" != "$primary_branch" ]]; then
  echo "error: HEAD is on '$current_branch' but config.md declares '$primary_branch'. Check out the right branch (git checkout $primary_branch) and re-run." >&2
  exit 1
fi
```

Surface these errors to the inspector as readable messages (not raw stderr) before halting — same style as the empty/multi-branch prompts above.

**Persist to `progress.md`:**

```bash
"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" set "branch=$primary_branch"
```

### Step 3 — Transition todos and record base commit + history baseline

(On re-entry, this whole step is skipped — the previously-captured `base-commit` and `history-baseline-version` are preserved. On legacy/partial-launch detection, the Step 3 capture is skipped but the advance 2 → 3 still runs.)

```bash
if [[ "${re_entry:-0}" == "0" && "${legacy_partial_launch:-0}" == "0" ]]; then
  "$CLAUDE_PLUGIN_ROOT/scripts/todo.sh" bulk-transition PENDING IMPLEMENTING --feature "$active_feature"
  base_commit="$(git rev-parse HEAD)"

  # Capture history-baseline-version: the highest finalized v[N] index for this
  # feature at stage-3 entry. The Stage-4 drift-completion probe (Item 1 of the
  # v11 plan) walks history versions K > baseline for kind=spec-update to detect
  # "this cycle's drift fired but the marker write was lost." Capturing 0 when
  # no history exists is correct (the probe treats null/missing as "unknown",
  # which is a different state — see Item 1's back-compat guard).
  data_root="$("$CLAUDE_PLUGIN_ROOT/scripts/data-root.sh")"
  history_dir="$data_root/workflow-stream/$active_feature/blueprints/history"
  # find, not a shell pattern: zsh stops the block when a pattern matches
  # nothing. [0-9][0-9]*, not \+: macOS sed has no \+. The $ anchor leaves
  # out .partial / .partial.tmp names.
  baseline_str="$(find "$history_dir" -mindepth 1 -maxdepth 1 -name 'v[0-9]*' 2>/dev/null \
    | sed -n 's|.*/v\([0-9][0-9]*\)$|\1|p' \
    | sort -n | tail -1)"
  baseline="${baseline_str:-0}"

  # Atomic batched write: base-commit + sub-flow + history-baseline-version
  # land together (or none of them, if anything in the batch fails validation).
  "$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" set \
    "base-commit=$base_commit" \
    "sub-flow=chain-in-progress" \
    "history-baseline-version=$baseline"
fi

if [[ "${re_entry:-0}" == "0" ]]; then
  "$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" advance 2
fi
```

### Step 3.5 — Generate `blueprints/current/primer.md`

Compose a compact context bundle for the brainstorming chain. The primer snapshots the parts of `requirements.md`, `config.md`, `summary.md`, and `progress.md` that the chain reads on every entry, so the chain can stay in the primer for the common case and drop into canonical files only when a gap surfaces.

```bash
primer_dest="$data_root/workflow-stream/$active_feature/blueprints/current/primer.md"
requirements_file="$data_root/workflow-stream/$active_feature/blueprints/current/requirements.md"
requirements_id="$("$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh" get "$requirements_file" id)"
# frontmatter.sh init overwrites — safe to re-run on retry.
"$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh" init primer "$primer_dest" \
  "REQUIREMENTS_ID=$requirements_id" \
  "FEATURE=$active_feature" \
  "DATA_ROOT=$data_root"
```

Then fill the body via `Edit`. Resolve the values up front so they go into the file as literals (the template body has no token substitution beyond frontmatter):

```bash
primer_branch="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get branch)"
primer_base_commit="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get base-commit)"
implementing_ids="$("$CLAUDE_PLUGIN_ROOT/scripts/todo.sh" list IMPLEMENTING --feature "$active_feature")"
```

Then write each section per the template's guide:

- **`## Active scope`** — `branch: <primer_branch>`, `base-commit: <primer_base_commit>`, and one bullet per id in `implementing_ids` (pull each item's description from the active cycle's `todo-list.md`'s matching line; resolve the path via `"$CLAUDE_PLUGIN_ROOT/scripts/quest.sh" dir`).
- **`## Goals (this cycle)`** — 5–20 line excerpt extracted from `requirements.md`'s `## Goals (this cycle)` section. Tighten — the chain reads the full file only if the primer is insufficient.
- **`## Journal context (active feature)`** — 5–20 line digest from the active cycle's `summary.md`'s `## Feature: <active_feature>` section (resolve the path via `quest.sh dir`), plus any items from `## Cross-cutting constraints` that materially affect this feature.
- **Skills** — replace the template's skills placeholder (the line beginning `<!-- skills:brief`) with the two `brief` blocks, verbatim and in this order; each brings its own heading, and an empty one adds nothing:

  ```bash
  active_feature="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get-active)"
  skills_block="$("$CLAUDE_PLUGIN_ROOT/scripts/skills.sh" brief "$active_feature" implement)"
  review_block="$("$CLAUDE_PLUGIN_ROOT/scripts/skills.sh" brief "$active_feature" review)"
  ```

  Write the non-empty ones of `$skills_block` and `$review_block`, in that order, in place of the placeholder line, with one blank line between them only when both are non-empty; when both are empty, delete the placeholder line. Do not list skills any other way — `config.md`'s `## Load on demand` stays reachable through the on-demand files.

- **`## Decisions`** — folded from `$data_root/workflow-stream/$active_feature/decisions.md` if it exists. Extract only stage sections that contain real entries (bullets), skipping sections that still hold their template HTML-comment placeholder:

  ```bash
  decisions_file="$data_root/workflow-stream/$active_feature/decisions.md"
  decisions_body="$("$CLAUDE_PLUGIN_ROOT/scripts/py.sh" - "$decisions_file" <<'PYEOF'
import sys, os, re
path = sys.argv[1]
if not os.path.isfile(path):
    sys.exit(0)  # absent file → empty output, leave placeholder
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n.*?\n---\n(.*)$', content, re.DOTALL)
if not m:
    sys.exit(0)  # malformed → empty output (validate-on-write will block writes anyway)
body = m.group(1)

# Split body into sections by top-level "## " headings.
sections = re.split(r'(?m)^(?=## )', body)

# Strip HTML comment blocks from each section, then keep only sections that
# still have a bullet line (`- ...`) — i.e., real entries rather than just a
# heading + placeholder comment.
out = []
for sec in sections:
    if not sec.strip().startswith('## '):
        continue  # leading prose before the first stage heading — drop
    # Remove any <!-- ... --> blocks (multi-line, non-greedy).
    cleaned = re.sub(r'<!--.*?-->', '', sec, flags=re.DOTALL)
    # Trim whitespace-only trailing lines but keep internal structure.
    cleaned = re.sub(r'\n{3,}', '\n\n', cleaned).rstrip() + '\n'
    # Keep section only if it has at least one bullet entry.
    if re.search(r'(?m)^- ', cleaned):
        out.append(cleaned)
print('\n'.join(out).rstrip())
PYEOF
)"
  ```

  If `decisions_body` is non-empty, replace the `_(none recorded)_` placeholder line inside the rendered primer's `## Decisions` section with the extracted body (which preserves stage section headings and their bullet entries verbatim). Use `Edit` against the just-rendered primer file.

  If `decisions.md` is absent OR every stage section is still placeholder-only (no real bullets), leave the `_(none recorded)_` placeholder untouched. **Do NOT delete the `## Decisions` heading itself** — the chain reads it positionally; an absent heading would be a different signal than "heading present, no decisions."

  This fold-in is **mandatory**, not optional: it is the only path by which verbal scope decisions reach the brainstorming chain (and `direct` mode), because `decisions.md` is intentionally excluded from the post-clear rehydration set. Skipping the fold-in silently strands those decisions.

The `## Execution-mode hints` section is template-emitted (Phase 5.3) and does not need editing — it carries the concrete thresholds for `subagent-driven-development` and `direct` mode that the chain reads when deciding execution.

The `## On-demand canonical files` section is template-emitted and does not need editing — it lists the files the chain should consult when the primer falls short.

### Step 4 — Ask the inspector to pick a planning mode

**Suggest a mode first.** Before showing the prompt (or, in auto mode, when `auto.sh planning-mode` printed `auto`), judge the feature's size from whichever of `primer.md`, `requirements.md` and `grounding-report.md` (same folder as `requirements.md`) exist, and set `suggested` to `brainstorming` or `direct`. Pick `brainstorming` when any of these holds:

- three or more IMPLEMENTING items or Goals items;
- the work spans more than one seam, or touches roughly 8+ files or 500+ lines;
- it changes a schema, wire contract, persisted data or public API;
- `## Shipped-code regression risks` in the grounding report lists a real risk;
- a Goals item leaves a design decision open or its acceptance criteria ambiguous.

Otherwise pick `direct`. When unsure, pick `brainstorming`. Keep the reason to one short clause naming what decided it (e.g. "one file, one Goals item, additive only").

Prompt the inspector:

**Auto mode.** If `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on` succeeds, run `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" planning-mode` — it prints `brainstorming`, `direct` or `auto`: the mode the inspector picked for this feature at the stage-2 blueprint stop, or else the one they chose when turning auto mode on. In express mode it always prints `direct`, so express never runs brainstorming or the size suggestion. On `auto` (no pick was made at the stop either), apply **Suggest a mode first** above, save the result with `progress.sh" set "planning-mode=<suggested>"`, and use it as the mode. Then run `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" answer "planning mode" "<mode>" --cmd /mi-plan-implementation` with that value (after an `auto` judgement, pass `"<mode> (<reason>)"` as the answer) and continue as if the inspector had replied it — do not show the prompt below. Otherwise show the prompt below unchanged.

> "Stage 3 — planning mode for `$active_feature`: I suggest **`<suggested>`** (<reason>).
>
>   - **`brainstorming`** — invokes the brainstorming → writing-plans → executing-plans / subagent-driven-development chain in an isolated session. Best for non-trivial features where the design isn't obvious from the requirements, or where you want the chain's design-question / spec-approval / plan-approval gates.
>   - **`direct`** — skips the brainstorming chain. I read `primer.md` (and any on-demand canonical files) and implement directly in this session. Best for straightforward features where the design is clear from the blueprint and you want to skip the chain ceremony. You'll still review the result at stage 5.
>
> Reply `ok` to keep my suggestion, or `brainstorming` / `direct` to override it."

Wait for the reply; `ok` (or any plain yes) means `suggested`. Persist the choice:

```bash
"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" set "planning-mode=<choice>"
```

Then dispatch on the value:

- `brainstorming` → continue to **Step 4a**.
- `direct` → continue to **Step 4b**.

### Step 4a — Brainstorming mode: invoke the Skill

Use the `Skill` tool to invoke the `brainstorming` skill with the following primer message. Substitute `<$data_root>` with the resolved data root (e.g. `millwright-inspector` by default; whatever `$data_root` evaluates to in this command's shell context) so the paths point at real files in the user's workspace.

```
I'm working on the "<$active_feature>" feature. Use these documents as primary context.

**Context loading order** (read in this order; only escalate when a gap appears):

1. **Required first read** — <$data_root>/workflow-stream/<$active_feature>/blueprints/current/primer.md
   Compact snapshot of active scope, goals, journal context, and the skills chosen for this feature. For most cycles this is all you need.

2. **On demand** — only if the primer leaves a gap on a specific topic:
   - <$data_root>/workflow-stream/<$active_feature>/blueprints/current/requirements.md — full goals / planned / non-goals
   - <$data_root>/workflow-stream/<$active_feature>/blueprints/current/config.md — full skills/rules + GIT BRANCH + Inspector Additions
   - <$data_root>/quest/<active-slug>/summary.md — feature-indexed journal digest for this cycle (the slug is recorded in `<$data_root>/quest/active.md`). Read `## Cross-cutting constraints` and `## Feature: <$active_feature>` first; other feature sections are reference-only
   - <$data_root>/quest/<active-slug>/todo-list.md — full feature breakdown for this cycle if you need PENDING/TODO context

**Work definition** (the scope I'm taking on this run):
The IMPLEMENTING items listed in primer.md `## Active scope` are the committed scope for this run. Sibling features in PENDING/TODO are out of scope.

Proceed with your normal brainstorming flow: clarifying questions → design sections → spec doc → writing-plans → execution. Do NOT worry about the mi-workflow — I'll resume it automatically after your chain finishes.

**Skills.** primer.md's `## Skills for this work (from config.md)` and `## Skills for reviewing this work` sections list the skills chosen for this feature at stage 2 (either may be absent). Load the relevant ones with the `Skill` tool before proposing the design, and list them in the spec. In the plan, every task an entry covers carries `**Skills:** <name> (load: Skill <name> or Read <path>)` for its implementer and `**Review skills:** <name> (load: Skill <name> or Read <path>)` for its reviewer — a task brief passes only the task's own section, so these lines are how skills reach those sub-agents. Paste the primer's `## Skills for reviewing this work` section into the final whole-branch reviewer and re-review dispatches, and its `## Skills for this work (from config.md)` section into the fix dispatch.

**Questions.** Ask each design question with the `AskUserQuestion` tool, not as free text, and wait for the answer. Give 2–4 options with your recommended one first (label ending "(Recommended)") and a one-line description each; use `multiSelect: true` when the options are not mutually exclusive. The tool adds "Other" itself. Fall back to a plain-text question only when no sensible option set exists. Spec-approval and plan-approval gates stay as the skill words them.
```

**Auto mode.** If `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on` succeeds, append this paragraph to the primer above before invoking the Skill (substitute the resolved plugin root):

```
**End-of-chain rules.** Read `"$CLAUDE_PLUGIN_ROOT/templates/auto-mode-chain-rules.md"` and follow it for this whole chain. When the design Q&A is done, the inspector may type `/mi-implement` to approve the design and move straight to spec → plan → sub-agent implementation.
```

Substitute `<$active_feature>` with the actual feature name read from the queue.

### Step 4b — Direct mode: implement in this session

The millwright (this session) owns the implementation directly — no Skill is invoked. Read the layered primer, implement, commit.

**Auto mode.** If `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on` succeeds, read `"$CLAUDE_PLUGIN_ROOT/templates/auto-mode-chain-rules.md"` now and follow it for the whole implementation: blocking questions are deferred, the open ones are walked through at the end, and its hand-back rule replaces the message in step 5. Its finishing rule does not apply — direct mode has no finishing step.

1. **Read `primer.md`.** Required first read.
1.5. **Load the skills** in `## Skills for this work (from config.md)` before editing the files they cover.
2. **Escalate to canonical files only as needed:**
   - `blueprints/current/requirements.md` — full goals / planned / non-goals
   - `blueprints/current/config.md` — full skills/rules + GIT BRANCH + Inspector Additions
   - the active cycle's `summary.md` (under `quest/<active-slug>/`) — `## Cross-cutting constraints` + `## Feature: <$active_feature>` first
   - the active cycle's `todo-list.md` (under `quest/<active-slug>/`) — full feature breakdown if PENDING/TODO context is needed
3. **Implement on the current branch.** Follow the project's conventions (CLAUDE.md, `.claude/rules/`). The IMPLEMENTING items in `primer.md` `## Active scope` are the committed scope for this run; sibling features are out of scope.
4. **Commit per logical unit of work.** Stage 4 reads `git log base-commit..HEAD` to confirm the chain produced commits — direct mode satisfies the same check by committing here.
5. **When done, hand off.** Tell the inspector:

   > "Direct implementation complete on `$primary_branch`. Commits: `<count>`. Type `/mi-continue` to advance to stage 4 (implementation diagrams + inspector review)."

   The Resume Handler in `/mi-continue` (current-stage = 3) treats brainstorming and direct modes identically — it only verifies that `git log base-commit..HEAD` is non-empty before generating diagrams. The inspector reviews the result the same way.

**Direct mode caveats.** Direct mode trades the chain's design-questions / spec-approval / plan-approval gates for speed. If, while reading the primer, you realize the feature is bigger than expected (multiple non-trivial design decisions, ambiguous acceptance criteria, novel domain), surface that to the inspector and ask if they want to switch to `brainstorming` instead — re-set `planning-mode=brainstorming` and proceed to Step 4a. In auto mode the inspector picked `direct` on purpose, so do not ask: print `auto: warning — <reason>; direct mode skips the design/plan gates` and keep implementing.

### Step 5 — Hand off

After Step 4a or 4b, stop responding in the mi-workflow context.

- **Brainstorming mode:** the inspector drives the chain through to the end of executing-plans / subagent-driven-development / finishing-a-development-branch. When the chain ends and control returns to the main session, the inspector types `/mi-continue` to resume at stage 4.
- **Direct mode:** the inspector reviews the implementation in chat as it happens; when done, types `/mi-continue` (same resume signal).

## Notes

- The brainstorming primer is a **layered load**: `primer.md` is the only required first read; the canonical files (`requirements.md`, `config.md`, `summary.md`, `todo-list.md`) are on-demand fallbacks for when the primer leaves a gap. The chain reads the codebase and any other context on its own as needed.
- `primer.md` is generated **just before** the chain is invoked (Step 3.5), so branch and base-commit are already validated/captured. It rotates with the rest of `blueprints/current/` on stage 8 and on `/mi-update-blueprint`, leaving an audit trail.
- Do not intercept questions from the brainstorming skill. The inspector owns those.
- If the inspector cancels mid-chain, state is already partially updated (todos = IMPLEMENTING, base-commit set, sub-flow = chain-in-progress, primer.md written). Use `/mi-abort-workflow` to clean up.

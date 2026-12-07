---
description: Launch a brainstorming review session for the active feature. Reads open findings from inspector-review.md and invokes brainstorming with those findings as work definition. The session runs ISOLATED from mi-workflow — same isolation model as stage 3. The inspector types /mi-continue after the session ends to resume the workflow.
---

# mi-review

**Runtime bootstrap.** Every `$CLAUDE_PLUGIN_ROOT` reference in this command's Bash blocks assumes a resolved plugin root; Claude Code does not inject the env var into Bash subshells. If it is empty in your shell, apply the canonical resolver (`docs/millwright-inspector-project.md` §8.14; reference implementation: `mi-continue.md` Step 1a) before the first Bash block: (1) inherited env var when it points at a working install, (2) `$PWD` when it is this plugin's source repo, (3) the `installPath` from `~/.claude/plugins/installed_plugins.json` — then export it, persist it to the per-cwd tempfile, and prepend the recovery one-liner to every subsequent Bash block. Refuse with an environmental diagnostic if none resolve.

**Running blocks.** Run each fenced `bash` block with the Bash tool (never the PowerShell tool), as written, in one call. Don't wrap a block in `bash -c`, `sh -c`, `zsh -c` or `eval`: Claude Code can't check a wrapped script, so it may stop for permission, and an unattended session denies it. The blocks run the same in bash and zsh; if one fails on shell syntax, stop and report it as a plugin bug instead of working around it.

**Delegation contract.** This command REQUIRES the sub-agents listed below; §8.13's main-read budget forbids main from doing their work itself. **Invoking `/mi-review` IS the user requesting them** — Claude Code's default "do not call the Agent tool unless the user requested it" (and any stricter house rule layered on it) does not reach a sub-agent this command names at the step that names it, so spawn them without asking for extra confirmation. The default still holds everywhere else: never spawn a sub-agent that neither this command nor an `mi-*` command it auto-fires names, and never invent fan-out to parallelize a step main is supposed to run. If a named delegation genuinely cannot run (type unavailable, harness refusal), say so and stop — never silently do its work in main. Sub-agents: `review-iteration-runner` (Step 3a.2.4 — one fresh sub-agent per brainstorming-mode iteration; direct mode spawns none). Canonical rule: `docs/millwright-inspector-project.md` §8.15.

**Review-loop driver.** Reads `inspector-review.md`, collects all open findings, and runs the review loop in main with one fresh sub-agent per iteration (brainstorming mode, Step 3a) or directly in main with no sub-agent dispatch (direct mode, Step 3b). Each iteration addresses the currently-open findings, asks the inspector for `approve` / `go again` / `abort`, and either exits or loops. Brainstorming mode's sub-agents handle cascade-scoped findings (`re-spec`, `re-plan`) inside their own context — those reads do not accumulate in main.

**Main-read budget (stage 6).** Allowed in main: `review-context.md`, `inspector-review.md` (open IR-IDs only via `review.sh list-open-summaries` excerpt — Phase 6.5). Forbidden in main: source reads for findings — delegated to per-iteration sub-agent in brainstorming mode (Phase 1.3) unless `direct` mode is selected AND all findings are scope=`fix` (Phase 1.2 auto-routing). See `docs/millwright-inspector-project.md` § "Main-read budget gates by stage" for the canonical table.

**`mi-review` does NOT advance past stage 6, and does NOT auto-fire `/mi-complete-workflow`.** After the loop exits via `approve`, the inspector types `/mi-continue` to resume mi-workflow; the post-review-session Review-Resume Handler in `/mi-continue` finalizes (advances 6 → 7 and auto-fires `/mi-complete-workflow`). (Auto mode: unless auto mode is on and `auto.sh approve-guard` passes — in which case `mi-review` invokes `/mi-continue` itself — the inspector types it.) In express mode `mi-review` always invokes `/mi-continue` itself once its fixes are done, with no approve guard (Step 3b).

There is no AI-driven review pass. Findings are authored by the inspector (during stage 5, and any time during the review loop). `mi-review` is a hand-off mechanism, not a reviewer.

## When invoked

- **Auto-fired** by `/mi-continue`'s Inspector Handler when the inspector types `/mi-continue` after writing findings into `inspector-review.md`.
- **Manually invokable** by the inspector at any point during stage 5 — useful if the inspector wants to start the brainstorming review session before the auto-fire path.

## Preconditions

- `progress.md`'s `active.current-stage` is 5 or 6.
- `inspector-review.md` exists.
- At least one finding in `inspector-review.md` has `status: open`. (If none are open, the workflow auto-completes — see `commands/mi-continue.md` Inspector Step 3a.)

## Execution

### Step 1 — Resolve inputs

```bash
data_root="$("$CLAUDE_PLUGIN_ROOT/scripts/data-root.sh")"
active_feature="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get-active)"
ov_file="$data_root/workflow-stream/$active_feature/implementation/inspector-review.md"
[[ -f "$ov_file" ]] || { echo "error: inspector-review.md not found at $ov_file" >&2; exit 1; }

open_ids="$("$CLAUDE_PLUGIN_ROOT/scripts/review.sh" list-open "$active_feature")"
[[ -n "$open_ids" ]] || { echo "no open findings — nothing to review. Type /mi-continue to run the clean-review finalizer (advances to stage 7 and auto-fires /mi-complete-workflow)." >&2; exit 0; }
```

### Step 1.5 — Clear-point gate (`stage-5-to-6`)

This step offers the inspector a `/clear` between stage-5 findings authoring and the stage-6 review session. The gate fires at most once per feature: on first entry it prints the recommendation and halts; on re-entry (whether the inspector cleared or skipped) it proceeds. It only arms while `current-stage` is still 5 — stage-6 re-launches of `/mi-review` (review-loop blueprint rotations, mid-review re-entry) and features activated before the gate shipped skip it silently.

```bash
current_stage="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get current-stage)"
if (( current_stage != 5 )); then
  gate_state="not-armed"        # stage-6 re-launch — never prompt, no ledger rows
elif "$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" has-clear-recommendation stage-5-to-6; then
  gate_state="already-fired"    # post-offer re-entry
else
  gate_state="first-entry"
fi
```

#### Step 1.5a — `decisions.md` write-check (always runs)

Before the gate decides, ensure any verbal decisions from the recent stage-5 conversation (manual-test run, findings Q&A, canonicalization overrides) have been persisted to `decisions.md`. This is mandatory: if the inspector clears on the strength of the recommendation (Step 1.5b), anything not in `decisions.md` is **lost** — the file is the only conversational carrier that survives the clear, and Step 2.5 folds it into `review-context.md` where the review sub-agents can see it.

Review the last several turns of the conversation. If they contain instructions, scope decisions, or constraints that are NOT captured in `inspector-review.md` IR blocks / `test/manual-test-results.md` / `requirements.md` / `config.md`, summarize them as bullets in `$data_root/workflow-stream/$active_feature/decisions.md` under the `## Stage 5 — Findings canonicalization` section.

```bash
decisions_file="$data_root/workflow-stream/$active_feature/decisions.md"
if [[ ! -f "$decisions_file" ]]; then
  # File doesn't exist yet — initialize it on first use.
  "$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh" init decisions "$decisions_file" \
    "FEATURE=$active_feature"
fi
# Then use Edit to append bullets to the `## Stage 5 — Findings canonicalization`
# section if any new decisions surfaced. Format per templates/decisions.md.tmpl:
#   - **YYYY-MM-DD** — <decision>. Reason: <why>.
# Skip the write entirely if the recent turns contain no review-relevant
# decisions — the placeholder comment can stay.
```

The write-check runs in every `gate_state` branch — late decisions caught between offer and resume (or during a stage-6 re-launch) should still land, and Step 2.5 re-folds `decisions.md` on every invocation. Only the ledger appends and the recommendation print differ between branches.

#### Step 1.5b — Branch on `gate_state`

**If `gate_state=first-entry` (print recommendation + halt):**

```bash
"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" add-clear-recommendation stage-5-to-6
"$CLAUDE_PLUGIN_ROOT/scripts/ledger.sh" append \
  "5" "/mi-review" "clear-offer-recommendation" "small" "main" \
  "stage-5-to-6 clear offered" || true
```

Then print the recommendation block to the inspector and **halt** — do NOT proceed to Step 2 in this branch (state stays at `current-stage=5`, `sub-flow` untouched):

**Auto mode.** If `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on` succeeds, print `auto: clear gate stage-5-to-6 — type /clear, then /mi-continue` instead of the recommendation below, and stop (the `decisions.md` write-check above has already run). Otherwise continue below unchanged.

> "Open findings for `$active_feature` are recorded; the stage-6 review session is next. **Recommended:** type `/clear`, then `/mi-continue` to enter the review session with a fresh main context.
>
> What gets carried across the clear:
> - `progress.md` (workflow state, including the `review-mode-suggestion`)
> - `implementation/inspector-review.md` (your findings as canonical `IR-NNN` blocks)
> - `test/manual-test-results.md` (manual-test outcomes, if a run happened)
> - `decisions.md` (any verbal decisions captured above — folded into `review-context.md` when the session starts)
>
> What gets discarded by the clear: the manual-test-run transcript and the findings back-and-forth. The IR blocks and results file are the canonical record; the chat history is not.
>
> Skip the clear (just type `/mi-continue` without clearing) if you have unsaved verbal context you specifically want to carry forward."

Then exit. The inspector's next `/mi-continue` re-enters the Inspector Handler (idempotent — canonicalization exits 0 on an already-canonical file), which auto-fires `/mi-review` again; this time the gate sees the flag and proceeds.

**If `gate_state=already-fired` (re-entry — offer was already shown; proceed):**

```bash
"$CLAUDE_PLUGIN_ROOT/scripts/ledger.sh" append \
  "5" "/mi-review" "post-offer-resume" "small" "main" \
  "stage-5-to-6 launcher resumed" || true

# Rehydration row — record the file set Step 2.5 reads to compose
# review-context.md post-clear. The gate does NOT itself read these here;
# the ledger row attributes the read class to the gate transition for
# analytics.
"$CLAUDE_PLUGIN_ROOT/scripts/ledger.sh" append \
  "5" "/mi-review" "progress.md, inspector-review.md, requirements.md, change-summary.md, manual-test-results.md, decisions.md" \
  "medium" "main" "stage-5-to-6 rehydration" || true
```

Fall through to Step 2.

**If `gate_state=not-armed` (stage-6 re-launch):** fall through to Step 2 with no ledger rows — the gate transition already happened (or predates the gate on a mid-flight feature); re-launches are not resumes.

We **cannot** distinguish "took the clear" from "skipped the clear" — both produce the same persisted state (the `clear-recommendations` array contains `stage-5-to-6` either way). This is fine functionally; telemetry honestly records `clear-offered` and `post-offer-resume` only, never a fake `clear-taken`.

### Step 2 — Mark sub-flow

```bash
"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" set "sub-flow=reviewing"
# Advance 5 → 6 if not already past.
current_stage="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get current-stage)"
if (( current_stage == 5 )); then
  "$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" advance 5
fi
```

### Step 2.5 — Generate `implementation/review-context.md`

Compose a compact snapshot of the context the brainstorming review session needs at every loop trip — active scope, goals, implemented surface, and open-findings cheat sheet. The chain stays in this snapshot for the common case and drops into canonical files only when a finding requires deeper context.

```bash
ctx_dest="$data_root/workflow-stream/$active_feature/implementation/review-context.md"
# Resolves to `!RAW!requirements-id: <uuid>` for an ordinary feature, or
# `!RAW!requirements-ids: [<uuid>, ...]` for a feature-test entry (which has
# no blueprints/current/requirements.md of its own — §1.2 of the
# feature-test-workflow spec). Same `{{REQUIREMENTS_FIELD}}` + `!RAW!` shape
# and the same oneOf gate `review.sh init` already established for
# inspector-review.md — this reuses that resolution rather than
# reimplementing the feature-test contributor walk a second time.
requirements_field="$("$CLAUDE_PLUGIN_ROOT/scripts/review.sh" resolve-requirements-field "$active_feature")"
# frontmatter.sh init overwrites — safe to re-run if /mi-review is invoked again.
"$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh" init review-context "$ctx_dest" \
  "REQUIREMENTS_FIELD=$requirements_field" \
  "FEATURE=$active_feature" \
  "DATA_ROOT=$data_root"
```

Then fill the body via `Edit`, following the template's section guide:

- **`## Active scope`** — write `branch` and `base-commit` from `progress.md` (`progress.sh get branch`, `progress.sh get base-commit`).
- **`## Goals (this cycle)`** — 5–20 line excerpt from `requirements.md` `## Goals (this cycle)`.
- **`## Implemented surface`** — two short lists. (a) Changed areas: prefer reading from `implementation/change-summary.md`'s `## Changed files` section when fresh — it already groups paths by area and notes adds/dels per file; check freshness with `commits.sh change-summary-fresh "$active_feature"`. If stale or missing, fall back to `commits.sh changed-files "$active_feature"` and group manually. Either way, do not paste diffs. (b) Diagrams: list every file under `implementation/diagrams/` with a one-line purpose pulled from its `diagrams/README.md`.
- **`## Open findings (snapshot)`** — one line per `IR-NNN` from `review.sh list-open "$active_feature"`, in the order they appear in `inspector-review.md`. Format: `IR-NNN (<severity>): <summary>`.
- **`## Manual test results`** (only when `workflow-stream/<feature>/test/manual-test-results.md` exists) — emit a header line `<passed>/<total> scenarios passed; <failed> failed.` followed by one line per failed scenario in results-file order, citing the most relevant family member per the priority rule below. Append the section to `review-context.md` after `## Open findings (snapshot)`. The `IR-NNN` citation MUST be resolved at generation time via `review.sh find-by-seed-id-family` — do NOT read from the results-file `Cited as IR-NNN:` cache (it can drift if the review session renumbered or merged blocks since auto-seeding). Algorithm:

  ```
  read manual-test-results.md frontmatter (passed, failed, total, plan-id, seed-family-id)
  emit "## Manual test results"
  emit "<passed>/<total> scenarios passed; <failed> failed."
  for each failed scenario S in results-file order:
    base_seed_id = "manual-test:" + seed_family_id + ":" + S.id
    family = review.sh find-by-seed-id-family "$active_feature" "$base_seed_id"
      # TSV: <IR-NNN>\t<seed-id>\t<status>, ordered by NUMERIC suffix ascending
      # (base = generation 0, then :r1, :r2, ..., :r10, :r11). NOT lexicographic.
    cited_row = pick from family in priority order:
      1. open regression IR with the highest numeric suffix (max-N where status=open and N≥1)
      2. else base IR if status=open
      3. else IR with the highest numeric suffix overall (regression or base) regardless of status
         — preserves traceability to the latest seeded artifact
      4. else empty (no IR exists for this scenario)
    if cited_row non-empty:
      cited_ir = cited_row.IR-NNN; cited_status = cited_row.status
      if cited_status == "open":
        emit "Scenario <S.id>: <S.observation_one_line>; cited in <cited_ir> (open)"
      else:
        emit "Scenario <S.id>: <S.observation_one_line>; cited in <cited_ir> (status: <cited_status>; no open seeded finding remains)"
      update results-file scenario S — set "Cited as IR-NNN: <cited_ir>" (refresh the cache)
    else:
      emit "Scenario <S.id>: <S.observation_one_line>; (auto-seed declined or all family IRs deleted — no IR)"
      update results-file scenario S — clear the cache by rendering exactly
        "- **Cited as IR-NNN:**" with no value after the colon (the literal string "null" is invalid)
  ```

  **Scoping.** "Failed scenario" means a `### <SCENARIO_ID> — ` block under `## Per-scenario verdicts` with `Verdict: fail`. Guided runs may also write `### INS-<n>` blocks under a `## Inspector-added checks` section (ad-hoc checks the inspector asked to record mid-walkthrough) — those are **not** plan scenarios: they have no seed-id, are excluded from the frontmatter counters, and must not be iterated here or given a `Cited as IR-NNN:` line. See `commands/mi-manual-test-run.md` § 3.3c and § 3.4 ("Parsing scope").

  Two important invariants: (1) the `Cited as IR-NNN:` field in `manual-test-results.md` is a **cache** populated by review-context generation, NOT by `/mi-manual-test-run` — auto-seed writes blocks but does not write back the resulting `IR-NNN` to the results file (it would race with the review session's renumbering). Review-context regeneration is the unique writer. (2) `find-by-seed-id-family` returning empty is a *recoverable* state, not an error: emit the "no IR" form and clear the cache to a blank-after-colon shape.

  Brainstorming sub-agents reading `review-context.md` get the manual-test signal in their first read with up-to-date IR citations, without main needing to re-narrate.

- **`## Decisions`** — folded from `$data_root/workflow-stream/$active_feature/decisions.md`. Per-iteration review sub-agents read `review-context.md` as their primary context source — this fold-in is the **only path** by which feature-scoped decisions reach them. Without it, a `stage-5-to-6` clear (or any decision written between stages 5 and 6) would silently strand decisions outside the sub-agents' view.

  Same body extraction recipe as `mi-plan-implementation` Step 3.5:

  ```bash
  decisions_file="$data_root/workflow-stream/$active_feature/decisions.md"
  decisions_body="$("$CLAUDE_PLUGIN_ROOT/scripts/py.sh" - "$decisions_file" <<'PYEOF'
import sys, os, re
path = sys.argv[1]
if not os.path.isfile(path):
    sys.exit(0)
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n.*?\n---\n(.*)$', content, re.DOTALL)
if not m:
    sys.exit(0)
body = m.group(1)
sections = re.split(r'(?m)^(?=## )', body)
out = []
for sec in sections:
    if not sec.strip().startswith('## '):
        continue
    cleaned = re.sub(r'<!--.*?-->', '', sec, flags=re.DOTALL)
    cleaned = re.sub(r'\n{3,}', '\n\n', cleaned).rstrip() + '\n'
    if re.search(r'(?m)^- ', cleaned):
        out.append(cleaned)
print('\n'.join(out).rstrip())
PYEOF
)"
  ```

  If `decisions_body` is non-empty, replace the `_(none recorded)_` line in the rendered review-context's `## Decisions` section with the extracted body via `Edit`. If `decisions.md` is absent OR every section is placeholder-only, leave `_(none recorded)_` untouched. **Do NOT delete the `## Decisions` heading itself** — the sub-agent prompt template references it positionally, and an absent heading is a different signal than "heading present, no decisions."

  This fold-in **always runs** at Step 2.5, independent of the `stage-5-to-6` clear-point gate (Step 1.5) — it is useful on every invocation, not just post-clear ones, because any decision written between stages 5 and 6 (with or without a clear) needs to reach the sub-agents. The gate's Step 1.5a write-check and this fold-in are the two halves of the survival path: 1.5a persists conversational decisions to `decisions.md`; 2.5 carries them into the sub-agents' view.

The `## On-demand canonical files` section is template-emitted and does not need editing. No `schemas/review-context.schema.yaml` change is required for the manual-test addition (the schema validates frontmatter only).

### Step 2.6 — Ask the inspector to pick a review mode

Read the suggestion that stage 5 (`/mi-continue` Inspector Step 1.6) persisted to `progress.md`:

```bash
suggestion="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get review-mode-suggestion 2>/dev/null || echo 'none')"
```

Branch the prompt's default and rationale on the suggestion:

**Auto mode.** If `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on` succeeds, run `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" answer "review mode" "direct" --cmd /mi-review` and continue as if the inspector had replied `direct` — do not show the prompt below. Otherwise show the prompt below unchanged.

**If `suggestion == "direct"`** (all open findings have `scope: fix` — stage 5 detected this when canonicalizing):

> "Review session — pick a mode for addressing the open findings on `$active_feature`:
>
>   - **`direct`** (default — recommended) — All N open findings are simple fixes (`scope: fix`). I'll address them myself in this session, applying patches directly. This skips the brainstorming chain ceremony and is the cheapest path when every finding is a fix.
>   - **`brainstorming`** — runs the loop in main with one fresh sub-agent per iteration. The sub-agent reads each finding's `scope:` as a hint and decides per-finding whether to `fix`, `re-implement`, `re-plan`, or `re-spec`. Use this if you want sub-agent dispatch even though findings are all fixes (e.g., to keep main context small).
>
> Reply `direct` (or just press Enter to accept the default), or `brainstorming` to override."

**Otherwise** (`suggestion == "brainstorming"` or `none` — keep the current default):

> "Review session — pick a mode for addressing the open findings on `$active_feature`:
>
>   - **`brainstorming`** (default) — runs the loop in main with one fresh sub-agent per iteration. The sub-agent reads each finding's `scope:` as a hint and decides per-finding whether to `fix` (patch), `re-implement`, `re-plan`, or `re-spec`. Best when findings span scope tiers, or when you want sub-agent dispatch to keep main context small (recommended for cycles with cascade-scoped findings).
>   - **`direct`** — I address the findings myself in this session, applying patches directly. Best when every finding is `fix` or simple `re-implement` (small refactors with clear acceptance criteria) and you want to skip the chain ceremony.
>
> Reply `brainstorming` or `direct`."

Wait for the reply. If the inspector presses Enter without typing (accept-default), use the suggestion-derived default (`direct` when suggestion was `direct`, `brainstorming` otherwise). Persist the actual choice:

```bash
"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" set "review-mode=<choice>"
```

Then dispatch on the value:

- `brainstorming` → continue to **Step 3a**.
- `direct` → continue to **Step 3b**.

The persisted `active.review-mode` records the inspector's actual choice; `active.review-mode-suggestion` stays as stage 5 set it (it is informational and re-readable for debugging/audit, not mutated by stage 6).

### Step 3a — Brainstorming mode: main-driven loop with fresh per-iteration sub-agents

**Architectural change from prior versions.** Step 3a no longer hands the entire `go again` loop to the brainstorming Skill. Main owns the iteration boundaries. Each iteration spawns one **fresh sub-agent** (`Agent` invocation with `subagent_type: millwright-inspector-development-machine:review-iteration-runner` — explicitly NOT a fork) that addresses the currently-open findings, returns a structured summary, and evaporates. Cascading scopes (`re-spec` / `re-plan`) still happen — but they happen *inside* the sub-agent's context, never accumulating in main.

This caps per-iteration main-context growth at the sub-agent's return summary (~500 tokens). A 10-iteration loop adds ~5k tokens to main instead of ~500k.

#### Step 3a.1 — Compute path constants

```bash
data_root="$("$CLAUDE_PLUGIN_ROOT/scripts/data-root.sh")"
quest_slug="$("$CLAUDE_PLUGIN_ROOT/scripts/quest.sh" current)"
review_ctx="$data_root/workflow-stream/$active_feature/implementation/review-context.md"
inspector_review="$data_root/workflow-stream/$active_feature/implementation/inspector-review.md"
quest_summary="$data_root/quest/$quest_slug/summary.md"
blueprint_dir="$data_root/workflow-stream/$active_feature/blueprints/current"
```

These are the paths the per-iteration sub-agent will reference. They do NOT change between iterations.

#### Step 3a.2 — Iteration loop

The loop runs while open findings exist AND the inspector has not typed `approve` or `abort`. Each iteration is one full address-pass.

##### Step 3a.2.1 — Read open IR-IDs

```bash
open_ids="$("$CLAUDE_PLUGIN_ROOT/scripts/review.sh" list-open "$active_feature")"
```

If `open_ids` is empty: this should not happen at iteration entry — Step 2 already short-circuits the no-findings case. If it does happen mid-loop (e.g., the inspector manually closed all findings), exit cleanly per Step 3a.2.6 `approve` branch.

##### Step 3a.2.2 — Refresh `review-context.md` body (skip on first iteration)

On iteration 1, `review-context.md` is fresh from Step 2.5 — skip this step.

On iterations 2+, the prior iteration may have committed code; the snapshot of `## Implemented surface` and `## Open findings (snapshot)` is stale. Refresh:

```bash
"$CLAUDE_PLUGIN_ROOT/scripts/review.sh" sync-refs "$active_feature" --refresh-body
```

`sync-refs --refresh-body` re-derives the two body sections from current git state and `review.sh list-open` output. The cache key `(requirements-id, base-commit, HEAD-at-iteration-start)` causes a no-op when nothing has moved — see `recommendations.md` § "Cache Key Specifications" → `review-context.md` body refresh.

##### Step 3a.2.3 — Pre-classify cascade context + compose delta primer (Phase 1.6 + 7.1)

For each open finding with scope ∈ {`re-spec`, `re-plan`}, read its block in `inspector-review.md` to extract IR-id, summary, and the file paths it references. Compose a small "cascade hints" section that the sub-agent prompt will include — paths and 1-line excerpts ONLY, never file content:

- For `re-plan` cascades: include the path to the most recent plan file under `docs/superpowers/plans/` (the plan the chain wrote at stage 3) and a 1-line note on which step the finding invalidates.
- For `re-spec` cascades: include both the plan path and the spec path under `docs/superpowers/specs/` plus a 1-line note on which design assumption the finding challenges.

The sub-agent reads the actual plan/spec files inside its own context. **Do NOT pre-fetch file contents in main** — embedding bytes in the sub-agent's prompt pays for them twice (once in main during prompt construction, once in the sub-agent during processing) and defeats the optimization.

**Delta primer (Phase 7.1).** For each cascade-scoped finding, also compose a delta primer the sub-agent will pass through when it invokes the cascading Skill (`brainstorming` for `re-spec`, `writing-plans` for `re-plan`). The delta primer tells the chain which sections to regenerate vs preserve, encouraging minimal-rework rather than full regeneration. Format:

```
DELTA PRIMER for <IR-NNN> (<scope>):

You already produced <plan path> in a prior iteration of this cycle.
<For re-spec: AND the spec at <spec path>.>

This finding invalidates: <one-line description of the invalidated section/step/assumption — extracted from the finding's details: body, NOT a re-read of the plan/spec content>.

Regenerate ONLY the affected sections. Preserve unchanged sections verbatim — they were correct in the prior iteration and the cycle's later work depends on their stability.

If during regeneration you discover the invalidation has a wider blast radius than initially identified, surface that in your return summary's `Findings / risks` so the inspector can decide whether to escalate (e.g., a re-plan finding that turns out to require a re-spec).
```

The delta primer is **best-effort guidance**, not a hard contract. The cascading Skill (`brainstorming`/`writing-plans`) is owned out-of-tree; whether it honors the "regenerate only X" framing depends on the Skill's training. In practice:

- A well-trained chain that recognizes the delta primer pattern will preserve unchanged sections and only re-derive the affected scope — saving substantial sub-agent context.
- A chain that doesn't recognize the pattern will regenerate fully — which is the same behavior as today (no regression). The sub-agent's context still evaporates after return, so the cost is bounded.

Either way, the delta primer doesn't introduce a failure mode. Worst case is no improvement; best case is meaningful cascade-cost reduction.

If no open finding has cascade scope, omit the cascade hints section AND the delta primer entirely.

##### Step 3a.2.4 — Spawn fresh sub-agent

Invoke `Agent` with `subagent_type: millwright-inspector-development-machine:review-iteration-runner`. The prompt is composed inline below. **Use `subagent_type` explicitly — a fork would inherit main's context and defeat the optimization.**

Before composing the prompt, build the skills block (re-derive the feature in this block — each bash block runs in a fresh shell; substitute the literal feature slug if `active_feature` is not set):

```bash
active_feature="${active_feature:-$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get-active 2>/dev/null || echo null)}"
skills_block="$("$CLAUDE_PLUGIN_ROOT/scripts/skills.sh" brief "$active_feature" implement)"
```

Sub-agent prompt template (substitute literals for `<...>` placeholders):

```
You are a fresh sub-agent invoked from `mi-review` Step 3a to address inspector review findings on the "<active_feature>" feature. Your context is isolated from the main session — main does not see your tool calls, only your final return summary.

**Required first reads (in order):**

1. <review_ctx> — compact snapshot of active scope, goals, implemented surface, and open findings. This plus inspector-review.md is enough for most cases.
2. <inspector_review> — canonical source of findings. Authoritative.

**On-demand fallbacks** (read only if a gap surfaces):
- <blueprint_dir>/requirements.md — full goals / planned / non-goals.
- <blueprint_dir>/config.md — skills, rules, GIT BRANCH, Inspector Additions.
- <blueprint_dir>/primer.md — original stage-3 launch primer.
- <quest_summary> — read `## Cross-cutting constraints` and `## Feature: <active_feature>`.

<skills_block — omit this line and the blank line after it when empty>

**Open findings to address this iteration:**

<bullet list of open IR-IDs with severity + scope + summary, derived from `review.sh list-open` and per-IR scope/summary lookups>

**Cascade hints** (only included when at least one open finding has scope ∈ {re-spec, re-plan}):

<for each cascade-scoped finding: IR-id + scope + plan path + spec path (re-spec only) + 1-line invalidation note>

**Delta primer** (Phase 7.1 — paired with each cascade hint):

<for each cascade-scoped finding: insert the DELTA PRIMER block constructed in Step 3a.2.3 — names the existing plan/spec paths, names the invalidated section, asks for minimal regeneration>

When you invoke the cascading Skill for a re-plan or re-spec finding, **include the delta primer verbatim in the Skill invocation prompt**. The primer asks the chain to preserve unchanged sections — that's the explicit intent of cascade pre-classification. If the chain regenerates fully despite the primer, that's expected for some Skill configurations and not a failure; surface it in `Findings / risks` only if the regeneration ignored an obvious preservation opportunity.

Read those plan/spec files yourself if you need their content. Main has NOT pre-fetched anything for you — passing file paths is intentional.

**How to address findings:**

The `scope` field on each finding is a hint, not a directive. Pick the smallest rework that genuinely addresses the root cause:
- `fix` — patch the existing code directly. Commit. Mark resolved.
- `re-implement` — re-do the affected sections (you may invoke `subagent-driven-development` for execution if it helps, but stay in this sub-agent's context). The existing plan stays.
- `re-plan` — regenerate the plan for the affected scope. The existing spec stays. **Pass the delta primer to `writing-plans`**: it asks the chain to preserve unchanged plan steps and only re-derive the affected ones.
- `re-spec` — full re-design. Regenerate spec + plan + commits. **Pass the delta primer to `brainstorming`**: when only one design assumption is invalidated, the chain may be able to preserve other spec sections rather than re-deriving the whole spec from scratch.

Process findings in descending order of impact: re-spec → re-plan → re-implement → fix. A higher-tier action supersedes lower-tier findings in the same pass — mark superseded findings `fixed` with `fix-note: "superseded by re-spec at iteration N"` (or re-plan, etc.).

**For each finding addressed**, commit your changes and call:

```bash
"$CLAUDE_PLUGIN_ROOT/scripts/review.sh" set-status "<active_feature>" <IR-NNN> fixed "<one-line fix-note>"
```

Use `wontfix` instead of `fixed` if a finding turns out to be invalid or already addressed. Do NOT mutate `progress.md` — that is mi-workflow's job, triggered later by the inspector's `/mi-continue`.

**One-iteration discipline:** address ALL listed open findings before returning — except a contradicting pair (below). Do not partially address and return. The main agent will spawn a new fresh sub-agent for the next iteration if the inspector types `go again`.

If two open findings ask for opposite things, fix neither. Leave both `open` and name them as `Needs inspector: IR-x vs IR-y — <one line>`. Put that line under Findings / risks.

---

Required return shape — return ONLY this structure. Do not narrate intermediate steps:

Result: success | partial | blocked
Artifacts changed:
- <path>: <one-line note on what changed>
Commits:
- <sha>: <commit subject>
Findings / risks:
- <short bullet, optional>
Main should read:
- <path>: <reason why main needs this>

Total return must fit under ~1k tokens. If your scope was too broad to summarize in 1k, return `Result: partial` and explain in Findings / risks; the main agent will re-scope.
```

##### Step 3a.2.5 — Receive sub-agent return

The fresh sub-agent returns one structured summary message (per the contract above). Parse it:

- `Result: success` — proceed to Step 3a.2.6 (ask inspector).
- `Result: partial` — surface the Findings/risks section to the inspector and ask whether to spawn another sub-agent for the unfinished work or to continue with the current state.
- `Result: blocked` — surface the blockage, ask the inspector how to proceed (often this means dropping into direct mode, or aborting).

##### Step 3a.2.6 — Surface summary to inspector; ask approve / go again / abort

After the sub-agent returns, surface its summary to the inspector in chat. Then prompt:

**Auto mode.** If `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on` succeeds, run `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" approve-guard "$active_feature"`. If it exits 0, run `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" answer "review approve" "approve" --cmd /mi-review`, treat the reply as `approve`, and then invoke `/mi-continue` yourself instead of telling the inspector to type it. If it exits 1, print its line (it names the findings that need the inspector — re-spec, re-plan, wontfix, still open) and then show the prompt below unchanged. Otherwise show the prompt below unchanged.

> "Iteration <N> complete. Resolved IR-IDs: `<list-from-summary>`. <Optional: surface 'Findings / risks' or 'Main should read' lines if non-empty.>
>
> Reply:
>   - `approve` — exit the review loop. I'll tell you to type `/mi-continue` to resume mi-workflow and finalize.
>   - `go again` — open `inspector-review.md` (any text editor) to add new findings (plain sentences are fine — I'll canonicalize them; or use the `### IR-NNN` block format directly). Then reply `go again` to start another iteration.
>   - `abort` — invoke `/mi-abort-workflow` to cancel the workflow."

Wait for the reply.

##### Step 3a.2.7 — Branch on reply

- **On `approve`:** Tell the inspector *"Review session approved. Type `/mi-continue` to resume the mi-workflow and finalize."* Exit Step 3a (do NOT call `progress.sh` for stage advance — the Review-Resume Handler in `mi-continue.md` owns finalization).
- **On `go again`:** The inspector may have added free-form findings to `inspector-review.md`. Re-canonicalize:
  ```bash
  # Re-run canonicalization + classify any new free-form spans
  "$CLAUDE_PLUGIN_ROOT/scripts/review.sh" canonicalize "$active_feature" || true
  # If spans were found, classify and add them per the Step 1.5 recipe in commands/mi-continue.md.
  # Then re-compute review-mode-suggestion (Step 1.6 recipe) so subsequent iterations reflect the new scope mix.
  ```
  Then loop back to Step 3a.2.1 for the next iteration.
- **On `abort`:** Invoke `/mi-abort-workflow`. Stop.
- **On any other reply:** Treat as a verbal concern. Either (a) ask the inspector to write it into `inspector-review.md` first if it's a substantive review finding (then loop back to Step 3a.2.7's `go again` branch), or (b) address it inline if it's a clarifying question (then re-prompt at Step 3a.2.6).

#### Step 3a.3 — Why this design

- **Per-iteration sub-agents cap main-context growth.** Each iteration the sub-agent's source-file reads, edits, and tool outputs stay in its disposable context. Main sees only the ~500-token return summary.
- **Cascades stay contained.** A `re-spec` or `re-plan` finding triggers significant re-reads inside the sub-agent (plan/spec/code). Those reads do not enter main.
- **Hand-off contract is preserved.** The terminal state is identical to the prior implementation: inspector types `approve`, then `/mi-continue`, and the Review-Resume Handler finalizes. Mi-workflow's state machine doesn't notice the internal refactor.
- **Main runs the iteration boundaries.** The inspector's `approve` / `go again` / `abort` is consumed in main, not inside a Skill primer. This makes the loop reentrant after session breaks: a break between iterations leaves the workflow in a recoverable state (`sub-flow=reviewing` is already set; the next `/mi-continue` falls back into Step 3a's loop logic).

### Step 3b — Direct mode: address findings in this session

The millwright (this session) addresses each finding directly — no Skill is invoked. The inspector interacts with the millwright in chat as fixes happen.

0. Load the skills in `skills.sh brief "$active_feature" implement` before editing the files they cover (nothing to load when it prints nothing).
1. **Read the required first reads:**
   - `implementation/review-context.md` — compact snapshot of active scope, goals, implemented surface, open-findings cheat sheet.
   - `implementation/inspector-review.md` — canonical findings (re-read on every `go again`).
2. **Process open findings in descending impact order:** `re-spec` → `re-plan` → `re-implement` → `fix`. A higher-tier action supersedes lower-tier findings in the same pass; mark superseded findings `fixed` with `fix-note: "superseded by re-spec at iteration N"` (or re-plan, etc.).
   - **Direct mode caveat:** if a finding's scope is `re-plan` or `re-spec`, it likely needs the chain's design / plan gates that direct mode skips. Surface that to the inspector and ask if they want to switch to `brainstorming` for the rest of the session — re-set `review-mode=brainstorming` and proceed to Step 3a. Only stay in direct mode for `fix` / simple `re-implement` findings. In auto mode, do not ask — print `auto: warning — <IR-NNN> is <scope>; direct mode may skip the design/plan gates it needs` for each such finding and stay in direct mode; the approve guard stops the flow later if the finding ends up re-spec/re-plan or wontfix.
3. **For each finding addressed**, commit the change and call:
   ```bash
   "$CLAUDE_PLUGIN_ROOT/scripts/review.sh" set-status "$active_feature" <IR-NNN> fixed "<one-line fix-note>"
   ```
   Use `wontfix` instead of `fixed` if the inspector agrees to skip it.
   In express mode (`"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get feature-mode` prints `express`) never set `wontfix`: there is no inspector to agree. A finding you would skip stays `open`, with its text and status untouched, and reaches the open-findings stop of `/mi-continue` Review-Resume Step 1. The same holds for both findings of a contradicting pair (rule 5).
4. **One-iteration discipline:** address ALL open findings before asking for approval — except a contradicting pair (below). Do not partially fix and ask.
5. **Contradicting findings:** If two open findings ask for opposite things, fix neither. Leave both `open` and name them as `Needs inspector: IR-x vs IR-y — <one line>`. Say it in your end-of-iteration summary.
6. **Loop pattern (same iteration boundaries as brainstorming mode, just no sub-agent dispatch):**
   1. Read `inspector-review.md`; list `open` findings.
   2. Address them per the rules above; commit; mark each resolved.

   **Express mode.** When `"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get feature-mode` prints `express`, do not run `auto.sh approve-guard` and do not show the prompt below: the answer is `approve`, whatever the guard would say. Finish the fixes first — every fix committed and every finding's status set. Then, in a later tool call, never in the same batch as the last fix, record the answer and invoke `/mi-continue` yourself:

   ```bash
   "$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" answer "review approve" "approve" --cmd /mi-review
   ```

   Findings left `open` (rule 3 and rule 5 above) are the only ones `/mi-continue` stops on. Check `feature-mode`, never `auto.sh is-on` — auto mode approves only after a passing approve guard. For any other value, continue below unchanged.

   **Auto mode.** If `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on` succeeds, run `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" approve-guard "$active_feature"`. If it exits 0, run `"$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" answer "review approve" "approve" --cmd /mi-review`, treat the reply as `approve`, and then invoke `/mi-continue` yourself instead of telling the inspector to type it. If it exits 1, print its line (it names the findings that need the inspector — re-spec, re-plan, wontfix, still open) and then show the prompt below unchanged. Otherwise show the prompt below unchanged.

   3. Tell the inspector: *"All open findings addressed (resolved: \<ids\>). Either: (a) reply `approve` to end the review session — then type `/mi-continue` to resume mi-workflow and finalize; (b) add new findings to `inspector-review.md` (plain sentences are fine — I'll canonicalize them) and reply `go again` so I re-read; (c) reply `abort` to invoke `/mi-abort-workflow`."*
   4. On `approve`: tell the inspector *"Review session approved. Type `/mi-continue` to resume the mi-workflow and finalize."* Then stop. Do NOT call `progress.sh` for completion — that's mi-workflow's job, triggered by `/mi-continue`.
   5. On `go again`: re-canonicalize free-form additions (run `review.sh canonicalize` + classify any new spans + `review.sh add` per the recipe in `mi-continue.md` Inspector Step 1.5). Then re-run `mi-continue.md` Inspector Step 1.6 to update `review-mode-suggestion` based on the new scope mix. Then refresh `review-context.md` body via `review.sh sync-refs --refresh-body` (Phase 1.4). Then re-call `review.sh list-open` and go to step 1.
   6. On `abort`: invoke `/mi-abort-workflow`. Stop.
7. **Existing scope rules** apply unchanged: pick the smallest tier that genuinely resolves the root cause; escalate if narrower tier leaves the cause in place.

### Step 4 — Hand off

After Step 3a (brainstorming) or Step 3b (direct), stop driving the mi-workflow. Both modes converge on the same terminal: the inspector types `approve` to end the session, then types `/mi-continue` to resume mi-workflow. In auto mode with a passing approve guard, `/mi-continue` was already invoked by Step 3a/3b; do not ask the inspector to type it. In express mode Step 3b always invoked it.

- **Brainstorming mode (Step 3a):** runs in the main session, but each iteration delegates to a fresh sub-agent (`subagent_type: millwright-inspector-development-machine:review-iteration-runner`) whose context evaporates on return. Main owns the iteration boundaries (`approve` / `go again` / `abort`); the sub-agent owns the per-iteration finding work. The inspector drives the loop to its terminal state by typing `approve`, then `/mi-continue` to resume mi-workflow.
- **Direct mode (Step 3b):** runs entirely in the main session — no sub-agent dispatch. Best when every open finding is `fix` or simple `re-implement` and the chain ceremony would just be overhead. The inspector reviews fixes inline; when satisfied, types `approve` to end the loop, then `/mi-continue` to resume.

`mi-review` does **not** advance past stage 6. The Review-Resume Handler in `/mi-continue` (see `commands/mi-continue.md`) handles the post-session work when the inspector types `/mi-continue` after the session ends: sanity-checking no `open` findings remain, marking `inspector-review-completed=true`, setting `sub-flow=none`, advancing 6 → 7, and auto-firing `/mi-complete-workflow`.

**Do not type `/mi-continue` while a Step 3a sub-agent is mid-iteration** (i.e., while you're waiting on the sub-agent's return summary, or while main is asking for `approve` / `go again` / `abort`). Answer the prompt first; type `/mi-continue` only after Step 3a has fully exited via the `approve` branch and returned control with a "type /mi-continue to resume" message.

## Delegation (built-in)

Brainstorming mode (Step 3a) **delegates by default**: every iteration spawns one fresh sub-agent that addresses the currently-open findings and returns a structured summary. This is the dominant context-optimization win in the entire mi-workflow — it caps per-iteration main-context growth at the sub-agent's return summary regardless of how many findings or cascade scopes are involved.

The earlier "cluster sub-agents for >5 findings" pattern (still mentioned in `docs/millwright-inspector-project.md` § "Delegation guidance") is now redundant in brainstorming mode — Step 3a's per-iteration sub-agent handles arbitrary finding counts inside its own context. Cluster delegation is only relevant in direct mode if a single iteration has >5 findings AND the inspector explicitly wants per-cluster sub-agents instead of one in-main pass; in practice, switching to brainstorming mode is simpler.

## Notes

- The Step 3a sub-agent prompt is a **layered load**: `review-context.md` + `inspector-review.md` are the required first reads; `requirements.md`, `config.md`, `summary.md`, and `primer.md` are on-demand fallbacks the sub-agent reads if a gap surfaces.
- `review-context.md` body is **refreshed each iteration** by Step 3a.2.2 via `review.sh sync-refs --refresh-body` (cache-keyed on `(requirements-id, base-commit, HEAD-at-iteration-start)` — no-op when nothing has moved). The frontmatter `requirements-id` is also synced if `/mi-update-blueprint` ran mid-loop. The sub-agent re-reads canonical files (`inspector-review.md`, `requirements.md`) when current state matters beyond the snapshot.
- `mi-review` does not generate findings. Authoring is the inspector's job (subjective concerns) and brainstorming's job (concerns surfaced during the session, written into `inspector-review.md` directly via the same `review.sh add` interface).
- Brainstorming exits in one of three ways:
  - **Approval (clean exit):** all findings resolved + inspector types `approve` → session ends. The inspector then types `/mi-continue`, which fires the Review-Resume Handler in `/mi-continue` to advance 6→7 and auto-fire `/mi-complete-workflow`.
  - **Abort:** inspector types `/mi-abort-workflow` mid-session → see `commands/mi-abort-workflow.md` for cleanup.
  - **Stuck / dead-end:** brainstorming may exit without addressing all findings. The Review-Resume Handler (triggered when the inspector types `/mi-continue`) detects open findings remaining and prompts the inspector to retry with `/mi-review` or to abort.
- The chain's spec/plan files (under `docs/superpowers/`) are not inputs and not tracked. Brainstorming regenerates its own artefacts internally as part of any cascade.
- There is no iteration cap. Brainstorming controls its own loop; the inspector ends it by typing `approve`.

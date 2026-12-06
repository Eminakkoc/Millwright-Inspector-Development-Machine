# Blueprint regeneration

Runbook for first-time blueprint generation by **`mi-apply-impact`** at stage 2. Generates the content of `workflow-stream/<feature>/blueprints/current/` — specifically `requirements.md`, `config.md`, and `diagrams/` — from the **active cycle's quest data** (the journal digest captured at stage 1, living under `quest/<active-slug>/`) plus the codebase, scoped to PENDING items for the active feature.

**Journal is NOT a stage-2 input.** The active cycle's `summary.md` (under `quest/<active-slug>/`; the slug is recorded in `quest/active.md`) is the authoritative digest of the journal, written by `/mi-run` at stage 1; stage 2 relies on it instead of re-reading `journal/`. This keeps the data flow one-way (`journal → quest cycle → blueprint → implementation`) and aligns with the design principle restated in `commands/mi-update-blueprint.md` ("journal and quest are intake artifacts that don't drift after stage 1.5"). If the cycle's `summary.md` is missing context this cycle needs, that is a stage-1 quality issue — surface it to the inspector rather than backfilling by re-reading the journal at stage 2.

This runbook is **not** used for mid-cycle blueprint refreshes. After stage 3, the implementation exists and is the source of truth for what the blueprint should reflect; mid-cycle refreshes are handled by `/mi-update-blueprint`, which has its own inline regeneration logic (see `commands/mi-update-blueprint.md` Step 4) that reads from the codebase + previous blueprint instead of quest data.

## Caller contract

Before following these steps, the caller must have:

- `$active_feature` — the kebab-case feature name (from `progress.md`'s `active.feature`).
- `$active_item_ids` — the newline-separated list of PENDING item ids in scope for this cycle. Compute via `todo.sh list PENDING --feature "$active_feature"`.
- An **empty** `blueprints/current/` directory. The caller runs `blueprints.sh ensure-current "$active_feature"` to guarantee the `current/` and `current/diagrams/` subpaths exist.

## Step A — Generate `requirements.md` (AI work)

Resolve the active cycle's quest folder and the workflow data root once and reuse them in the rest of this runbook:

```bash
quest_dir="$($CLAUDE_PLUGIN_ROOT/scripts/quest.sh dir)"
data_root="$($CLAUDE_PLUGIN_ROOT/scripts/data-root.sh)"
```

Read `$quest_dir/todo-list.md` and `$quest_dir/summary.md` (the journal digest from stage 1). Do NOT read `journal/` directly — the cycle's `summary.md` is the authoritative digest; stage 2 is purely quest-driven.

**Optional: read `blueprint-lessons.md` when present.** If Pre-Step A wrote a
`blueprint-lessons.md` for this feature (i.e. `lessons-learned.md` existed at
stage entry), read its `## Selected lessons` body before composing the
requirements body. The frontmatter `selected-count` indicates whether the
section is worth reading — when `selected-count > 0`, the lessons should
inform Goals / Planned / Non-goals wording. The artifact lives at
`workflow-stream/<active_feature>/implementation/blueprint-lessons.md`.

When the artifact does not exist (no-lessons-file path) or `selected-count == 0`,
skip this read — there are no applicable lessons.

`summary.md` is feature-indexed. Read **only** `## Cross-cutting constraints`, `## Out-of-scope`, and `## Feature: <$active_feature>` — other features' sections belong to other cycles. The `features:` frontmatter lists what's available; if `$active_feature` isn't in there, that's a stage-1 quality issue and should be surfaced rather than backfilled.

Also gather the backlog set:

```bash
planned_ids="$($CLAUDE_PLUGIN_ROOT/scripts/todo.sh list TODO --feature "$active_feature")"
```

Create the file. `TODO_ITEM_IDS` must be a comma-separated list — `$active_item_ids` arrives from `todo.sh list` as newline-separated, so reshape it before substituting:

```bash
dest="$data_root/workflow-stream/$active_feature/blueprints/current/requirements.md"
todo_list_id="$($CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh get \
  "$quest_dir/todo-list.md" id)"
todo_item_ids_csv="$(printf '%s\n' "$active_item_ids" | paste -sd, -)"
$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh init requirements "$dest" \
  "TODO_LIST_ID=$todo_list_id" \
  "TODO_ITEM_IDS=$todo_item_ids_csv" \
  "FEATURE=$active_feature"
```

The schema requires `todo-item-ids` to be a non-empty array of strings. Each item-id (e.g. `PAY-001`, `AUD-002`) is alphanumeric, so the comma-separated list lands cleanly inside the template's `[{{TODO_ITEM_IDS}}]` brackets.

### Codebase-grounding pass (delegated to a fresh sub-agent)

Before writing the requirements body, do a **bounded codebase pass** scoped to the active feature's PENDING todo items. The goal is to anchor each requirement item to the **existing seam** where the change lands (a service folder, a module, a layer, a hook point), so Goals describe a high-level solution sketch rather than a pure restatement of intent. This pass also gives Step C the inputs it needs to render existing-vs-new diagrams.

**Delegate this pass to a fresh sub-agent.** The grounding pass involves reading 5+ candidate files per todo item — those reads, if done in main, accumulate in main context for the rest of the workflow (stages 2 through 8). Instead, spawn a fresh sub-agent (`Agent` invocation with `subagent_type: millwright-inspector-development-machine:codebase-grounder` — explicitly NOT a fork) whose context is disposable. The sub-agent walks the seam, classifies, and writes a structured `grounding-report.md`; main reads that report (small, ~2–4 KB) instead of the seam (large, ~60k tokens).

**Initialize the report.** Before invoking the sub-agent, create the destination file with valid frontmatter so it's writable when the sub-agent fills the body. The sub-agent will overwrite frontmatter fields (notably `seam-classification`) at write time; we just need the skeleton in place:

```bash
impl_dir="$data_root/workflow-stream/$active_feature/implementation"
mkdir -p "$impl_dir"
report_dest="$impl_dir/grounding-report.md"
$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh init grounding-report "$report_dest" \
  "FEATURE=$active_feature" \
  "SEAM_CLASSIFICATION=mixed"
```

`SEAM_CLASSIFICATION=mixed` is a placeholder; the sub-agent recomputes and overwrites it via `frontmatter.sh set` after analyzing the seam.

**Spawn the sub-agent.** Invoke `Agent` with `subagent_type: millwright-inspector-development-machine:codebase-grounder`. Compose the prompt from the template below. Substitute `<placeholder>` literals with concrete values from the caller context. Notable substitutions:

- <blueprint_lessons_path>: the path computed in `commands/mi-apply-impact.md` Step 1.5. Pass the empty string if Pre-Step A was skipped (no lessons-learned.md).

Sub-agent prompt template:

```
You are a fresh sub-agent invoked from `mi-apply-impact` Step A to do the stage-2 codebase-grounding pass for the "<active_feature>" feature. Your context is isolated from the main session — main does not see your tool calls, only your final return summary.

**Required first reads:**

1. <quest_dir>/todo-list.md — find the items in scope this cycle: <comma-separated active_item_ids>. Read each item's description.
2. <quest_dir>/summary.md — read `## Cross-cutting constraints` and `## Feature: <active_feature>` sections.

**Lessons from prior PR reviews (filtered for blueprint relevance):**

The file <blueprint_lessons_path> contains lessons selected from
lessons-learned.md that may apply to this cycle's blueprint. Read its
`## Selected lessons` section before classifying seams or picking
pre-existing components. Each lesson's `relevance:` line ties it to a
specific concern in this cycle.

If <blueprint_lessons_path> does not exist or its `selected-count` is 0,
skip this read — there are no applicable lessons. Do not count this read
against the per-item file budget; the artifact is a small intake file
(~1–4 KB), not a seam read.

**Your task — for each item id in scope:**

1. Identify the smallest set of existing files / folders / symbols the item naturally touches. Heuristics: keyword grep, neighboring features in the same feature folder, sibling files in the obvious module (e.g., for "add to cart" → `services/`, `routes/`, the existing cart entity if any).
2. Note the seam name (`services/`, `events/`, `domain/cart/`, etc.) and any pre-existing component the new functionality must integrate with (e.g., a base service class, an existing repository, an event bus).
3. **Classify the seam** as one of `backend | frontend | mixed | infra`. Use this allowlist of folder patterns — if multiple buckets match across this item's reads, classify as `mixed`:
   - `backend`: `services/`, `controllers/`, `routes/`, `domain/`, `models/`, `repositories/`, `events/`, `workers/`, `jobs/`, `handlers/`, `api/`.
   - `frontend`: `components/`, `pages/`, `views/`, `screens/`, `hooks/`, `containers/`.
   - `infra`: `migrations/`, `terraform/`, `k8s/`, `ci/`, `scripts/`.

   Projects with non-standard layouts: pick the closest match by intent (a folder of HTTP request handlers is `backend` even if it's named `endpoints/`). When the closest match is genuinely ambiguous, prefer `mixed` over guessing.

4. **Assess the item's impact on already-shipped code.** The codebase you are reading is already shipped and working; this cycle lands on top of it. For this item, establish:
   - **Who depends on the seam today** — call sites of the functions/classes it touches, routes or events it exposes, DB tables/columns it reads or writes, UI flows that reach it. Find them by searching for the symbol / route / column name; do not assume "nothing calls this". Symbol searches are cheap and do NOT count against the ≤ 5-file budget — only files you open do.
   - **What this item would change for them** — signature or contract changes, tightened validation that existing data may violate, altered response shapes, renamed/removed symbols, changed defaults, new required fields, migrations.
   - **What must keep holding** — the specific existing behavior that is load-bearing and must survive the change, and the cheapest way to observe it (a route response, a log line, a DB row, an existing test).

   Record the result as the item's `**Shipped-code impact:**` bullet. `none — additive only (no existing caller reaches this path)` is a valid answer for a genuinely greenfield item, but it must be a conclusion you reached by looking, not a line you skipped. This bullet is load-bearing downstream: main turns it into the requirements item's own shipped-code-impact bullet, the blueprint reviewer judges regression findings against it, and stage 5's manual-test plan turns it into regression-seam scenarios.

5. **Classify the cycle flavor** as one of `greenfield | bugfix | improvement`. Detection rules (apply in order; first match wins):

   - **Bugfix** if the todo description contains an explicit defect signal: keywords like "fix", "bug", "broken", "regression", "crash", "incorrect", "resolve issue", or links to a defect ticket; AND the seam already contains the targeted functionality (the buggy code is what's being fixed).
   - **Improvement** if the seam already contains a working version of the feature the todo names AND the todo description signals enhancement: keywords like "improve", "extend", "optimize", "enhance", "expand", "upgrade", "speed up", "make … faster / more accurate / more reliable".
   - **Greenfield** otherwise — the seam either is empty for this todo or doesn't yet contain the targeted functionality. This is the default; ambiguous items fall here.

**Bounding rules** (this is a stage-2 pass, not a full read of the project):

- Diff hunks aren't available yet — let the todo description and feature folder structure drive your reads.
- ≤ 5 files per todo item; skip generated/vendor/lock/build artefacts. If you needed to read more than that to identify the seam, surface that as a finding/risk in your return summary — main will flag it to the inspector.

**Greenfield case.** If the project is empty or has no relevant existing seams (first-cycle bootstrap), the per-item finding has empty `Pre-existing components` and flavor `greenfield` — that's correct, there's nothing to anchor to. Do not fabricate seams that don't exist yet.

**Write the report.** Fill `<report_dest>` (already initialized with frontmatter by main):

1. **Update the `seam-classification` frontmatter** to the overall classification across all items in this cycle (`backend` if every item is backend; `frontend` if every item is frontend; `mixed` if items span buckets; `infra` if every item is infra). Use `scripts/frontmatter.sh set <report_dest> seam-classification <value>`.
2. **Fill `## Per-item findings`** with one subsection per item id (`### <ITEM-ID> — <description>`) covering: seam, pre-existing components, cycle flavor, **shipped-code impact**, notes. Every item gets a `**Shipped-code impact:**` bullet — no omissions; write `none — additive only (no existing caller reaches this path)` when that is the honest finding. Follow the template's example.
3. **Fill `## Shipped-code regression risks`** with the cross-item view: one bullet per distinct risk (not one per item), naming the shipped symbol/contract at risk, its consumers, the items that touch it, what must keep holding, and the cheapest observable check. Write `- (none — no in-scope item touches shipped behavior)` when the whole cycle is genuinely additive. Leaving the section empty is a defect — main and the stage-5 test plan both read it.
4. **Fill `## Overall seam summary`** with 2–4 bullets summarizing the cross-item picture and the classification rationale.
5. Validate the file: `scripts/frontmatter.sh validate <report_dest> grounding-report`.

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

Total return must fit under ~1k tokens.
```

**Receive the sub-agent return** and proceed. Main now reads `$report_dest` to extract:
- The `seam-classification` frontmatter value (drives Step C's optional-structural-diagram decision).
- The per-item findings (drive the Goals body — phrasing follows the cycle flavor noted in each subsection; the `**Shipped-code impact:**` bullet becomes the Goals item's own shipped-code-impact bullet).
- The shipped-code regression risks (drive the compatibility wording across Goals items and, at stage 5, the manual-test plan's regression-seam scenarios).
- The overall seam summary (provides the cross-item context for Goals composition).

**If the report has no `## Shipped-code regression risks` section, or a per-item subsection is missing its `**Shipped-code impact:**` bullet**, do not silently proceed on an assumption of safety: say so in the stage-2 hand-off message (Step 3.2 of `mi-apply-impact`) so the inspector knows the regression assessment is incomplete, and write the affected Goals items' shipped-code-impact bullets as `unassessed — the grounding pass did not cover this` rather than inventing a reassuring answer.

The grounding pass writes nothing else on its own — the report is the only artifact. The findings feed Goals (below) and the diagrams in Step C.

Then write the requirements body with **three clearly-labeled scope sections**:

1. **`## Goals (this cycle)`** — describe what the active items (`$active_item_ids`) deliver: goals, constraints, acceptance criteria. Each Goals item should **name the existing seam** identified by the codebase-grounding pass above and sketch the high-level solution shape. The phrasing follows the cycle flavor classified in step 5 of the grounding pass:

   - **Greenfield** — phrase as additive: "add a new service under `services/` to handle add-to-cart, plugging into the same request/response contract as the other REST services in that folder."
   - **Bugfix** — phrase as a behaviour change against the existing seam: "change the existing `services/CartService.addItem` path so quantity 0 no longer creates an empty cart row; the corrected behaviour rejects the request with 400 and leaves the cart untouched." Include reproduction conditions and the corrected behaviour inline so the acceptance criteria are explicit.
   - **Improvement** — phrase as an extension or upgrade of the existing capability: "extend the existing `services/CartService.addItem` to also accept bulk-add requests; keep the single-item path unchanged." Be specific about what changes versus what's preserved — the chain at stage 3 needs to know which existing behaviour is load-bearing.

   This is the primary deliverable.

   **Shipped-code impact bullet (mandatory on every Goals item).** The project is already shipped and working — a requirement that only describes the new behaviour is half a requirement. Give every Goals item a nested `- **Shipped-code impact:** …` bullet (2-space indent, alongside the acceptance-criteria bullets), sourced from that item's `**Shipped-code impact:**` line in `grounding-report.md`. It states three things in one or two sentences:

   1. **What already-shipped behaviour this item touches** — the named call sites, consumers, routes, events, tables, or UI flows that depend on the seam today.
   2. **What changes for them** — signature/contract change, tightened validation, altered response shape, new required field, migration; or explicitly *nothing*.
   3. **What must keep holding** — the load-bearing existing behaviour that must survive, phrased so it can be verified.

   ```markdown
   - **CART-002** — Extend `services/cart/CartService.addItem` (add-to-cart path) to accept bulk add requests.
     - Acceptance criteria: a bulk request adds every line atomically; a single-item request behaves exactly as today.
     - **Shipped-code impact:** `CartService.addItem` is called by `routes/cart.ts` (cart HTTP routes) and `jobs/AbandonedCartJob.ts` (reminder emails), both single-item and both reading `{ ok, cartId }`. The single-item signature and return shape stay unchanged — bulk arrives as a separate entry point — so both callers keep working untouched.
     - _In plain terms:_ …
   ```

   Unlike `_In plain terms:_`, this bullet **is normative** — it constrains the implementation and the blueprint reviewer flags items whose shipped-code impact is missing, contradicted by the code, or silently breaking. Rules:

   - **Never omit it.** `**Shipped-code impact:** none — additive only; no existing caller reaches this path.` is a complete and valid answer for a genuinely greenfield item. Silence is not.
   - **Name real symbols.** Take them from the grounding report; do not invent call sites. If the grounding pass did not assess the item, write `unassessed — the grounding pass did not cover this` and surface it in the hand-off message rather than guessing.
   - **Deliberate breaks are allowed, silent ones are not.** When an item intentionally changes shipped behaviour, say so and say what happens to the existing consumers (migrated, versioned, dropped with the reason).
   - **Keep it at requirement altitude** — which behaviour and which consumers, not which lines of code.

   `## Planned` and `## Non-goals` items do **not** carry this bullet: they change nothing this cycle, so there is nothing to assess. (`## Planned` items keep their forward-compat design guidance; that is a different question.)

   **Altitude rule (applies to all three flavors).** Name the seam, sketch the integration, describe behaviour at the input/output level; do **not** prescribe code-level details. "Add a service in `services/`" / "change `CartService.addItem` to reject quantity 0" / "extend `CartService.addItem` to accept bulk arrays" are the right altitude. "Add `CartService.addItem(itemId, quantity)` returning `{ ok, cartId }`" is too low — that belongs in the brainstorming spec at stage 3. The seam-naming is a hint, not a contract; the chain may pick a different approach during brainstorming, in which case the stage-4 drift check + `/mi-update-blueprint` flow rotates the blueprint to match.

2. **`## Planned (future cycles)`** — list each unselected TODO item (`$planned_ids`) from the same feature with a short line that names the item id, what it delivers, and **what architectural seam the current implementation needs to leave open for it**. Example:

   ```markdown
   ## Planned (future cycles)

   These items belong to the `authentication` feature and will land in a later cycle. The implementation in this cycle must not lock in choices that would require a rewrite when they arrive.

   - **AUTH-003** — JWT with role claim (Employee | Admin).
     Design guidance: the current session primitive should be wrapped behind a
     narrow interface (`getCurrentUser()` / `requireRole()`) so the underlying
     mechanism can swap to JWT without touching call sites. Do not leak session
     shape (cookies, session table) into domain code.
   ```

   Skip this section entirely if `$planned_ids` is empty.

3. **`## Non-goals (out of scope)`** — reserved for things **explicitly excluded from the feature's roadmap** — captured at stage 1 in the cycle's `summary.md` (any journal-sourced exclusions are already digested there; under `quest/<active-slug>/`), or in `config.md`'s `## Inspector Additions`, or via inspector statements in chat. These are NOT on the TODO list. If there are none, omit the section.

**Plain-language explanation after every item (reader aid).** Directly beneath **each** item in all three sections — every `## Goals` item, every `## Planned` item, and every `## Non-goals` item — add a **nested** sub-bullet (2-space indent, alongside any acceptance-criteria bullets) that restates the item in everyday language and gives one concrete example:

```markdown
- **PAY-001** — Add a webhook (Stripe calls us) receiver under `services/payments/` (payment handlers) that validates incoming Stripe events.
  - Reject malformed events with an HTTP error.
  - Acceptance criteria: events with invalid signatures are rejected; valid events return success.
  - **Shipped-code impact:** the existing `services/payments/` router and its `/payments/*` routes stay as they are — this adds a sibling route, so the shipped checkout flow — `routes/checkout.ts` (checkout endpoint) calling `PaymentService.capture` (charges the card) — is untouched and must keep working end to end.
  - _In plain terms:_ Stripe "phones home" to tell us about payments; this adds the phone line and checks the caller really is Stripe before we trust the message. _Example:_ a forged request with a bad signature is turned away, while a genuine `payment_intent.succeeded` from Stripe is accepted.
```

Two hard rules: (1) the explanation MUST be a **nested** sub-bullet (2-space indent) so the blueprint-review enumerator treats it as part of the item, not as a separate reviewable requirement; (2) it is **non-normative** — a reader aid only. Keep it to 1–2 sentences of plain language plus one concrete example; do **not** introduce new requirements, seams, acceptance criteria, or scope in it, and keep it consistent with the item above it. For `## Planned` / `## Non-goals` items that carry no other sub-bullets, the single `- _In plain terms:_ … _Example:_ …` line is the item's only nested bullet.

**Inline glosses on references and abbreviations (reader aid).** The inspector reads this file to approve it, and a bare item id, path, symbol, link, or acronym costs them a lookup to understand a sentence. Whenever an item — in its top-level bullet **or any of its nested sub-bullets**, including `**Shipped-code impact:**` and `_In plain terms:_` — names one of the following, put a gloss of **at most 3 words** in parentheses immediately after it, on **first mention within that item**:

| What | Gloss it as | Example |
|---|---|---|
| Another item id | what that item delivers | `AUTH-003 (JWT role claims)` |
| A file / folder / module path | what lives there | `services/payments/ (payment handlers)` |
| A symbol — function, class, table, route, event | what it does | `CartService.addItem (add-to-cart path)` |
| A link or document reference | what it contains | `docs/api-contract.md (response shapes)` |
| An abbreviation or acronym | its plain expansion | `JWT (signed login token)`, `SSE (server-push stream)` |

Rules:

- **≤ 3 words, plain language.** The gloss is the shortest thing that saves the lookup. No jargon inside a gloss — `JWT (JSON Web Token)` re-states the acronym without explaining it; `JWT (signed login token)` is the right altitude.
- **First mention per item, every item.** Gloss a reference once inside an item and never again in that item's later sub-bullets. Items are read one at a time (and reviewed one at a time), so a reference that reappears in a *different* item is glossed again there — repetition across items is correct, repetition inside one item is clutter.
- **Non-normative.** A gloss never adds scope, constraints, acceptance criteria, or a seam. If the explanation needs more than 3 words, it belongs in the item body or the `_In plain terms:_` bullet, not in parentheses.
- **Skip when redundant.** If the surrounding sentence already says what the reference is (`the existing add-to-cart path \`CartService.addItem\``), adding `(add-to-cart path)` is noise — leave it out. Same for universally-known terms: HTTP, URL, JSON, ID, API, CLI, UI, DB need no gloss.
- **Never rename to avoid a gloss.** The reference itself stays verbatim — an item id, path, or symbol must remain copy-pasteable and greppable. The gloss goes *beside* it, never *instead of* it.

**Critical distinction:** "Planned (future cycles)" items WILL be implemented — just later. The design of this cycle must accommodate them. "Non-goals" items are truly out of scope and can be assumed away.

**Note on scope of `todo-item-ids`.** The array captures the items that *initiated* the current cycle — not every concern discovered during brainstorming. Scope expansions that surface mid-cycle land in the requirements body but do not retroactively invent new todo ids; manage those via `/mi-update-todo-list add ... IMPLEMENTING`.

### Step A — backfill the blueprint-lessons cross-reference (when present)

If the Pre-Step A lessons-filter ran (i.e. `lessons-learned.md` existed at
stage entry), backfill the freshly-written `requirements.md`'s id into
`blueprint-lessons.md`'s `requirements-id` field so the two artifacts
cross-link per Rule 2 of the workflow spec. Skip when the artifact was
never created (no-lessons-file path).

Both calls are guarded: `frontmatter.sh get` runs under `set -e`, so an
unguarded failure would abort `mi-apply-impact` before the warn-on-failure
on the `set` call could fire.

```bash
if [[ -f "$blueprint_lessons_path" ]]; then
  requirements_id="$("$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh" get \
    "$dest" id 2>/dev/null || true)"
  if [[ -n "$requirements_id" ]]; then
    "$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh" set \
      "$blueprint_lessons_path" requirements-id "$requirements_id" \
      || echo "warning: requirements-id backfill failed for blueprint-lessons.md" >&2
  else
    echo "warning: could not read requirements-id from $dest; skipping blueprint-lessons backfill" >&2
  fi
fi
```

`$dest` is the `requirements.md` path from earlier in this step;
`$blueprint_lessons_path` is the path computed in `mi-apply-impact.md` Step 1.5.

## Step B — Generate `config.md` (auto + manual sections)

**Skill selection (1.11.0).** Fill the auto block from three inputs — never by listing `.claude/skills/` or `.claude/rules/` yourself:

1. `"$CLAUDE_PLUGIN_ROOT/scripts/skills.sh" inventory` — every installed project skill, enabled-plugin skill and project-scope catalog skill (TSV `name kind origin description path needs`).
2. The `## Requested skills` lines of the cycle's `summary.md` whose `features:` names this feature or `all` (`quest.sh dir` gives the folder). A missing heading means no requests.
3. `"$CLAUDE_PLUGIN_ROOT/scripts/skills.sh" lookup <names…>` for every requested name and `bundle:<name>`, to classify it (`kind`, `scope`; bundles expand into their members).

Use `grounding-report.md` and the Goals as relevance input. Drop every `(excluded)` name everywhere — it must not appear in any section. Then place each candidate:

| Candidate | Goes to |
|---|---|
| requested, not a skill (rule, plugin, MCP server, hook — including such bundle members), or a `scope: user` catalog skill | left out; reported at hand-off |
| requested + installed (`kind=skill`) | `## Skills` |
| requested + `catalog-skill` with `needs` = `-` | `## Catalog suggestions`, `requested: journal` |
| any `catalog-skill` whose `needs` ≠ `-` | left out (reported only when requested) |
| `broken` | left out; reported with `catalog add <name> --force` |
| requested, `unknown` everywhere | left out; reported |
| `(unresolved)` request, or your own useful pick | installed → `## Skills` / `## Load on demand`; catalog → `## Catalog suggestions`, `requested: no` |

Your own installed picks go to `## Skills` only when a Goal clearly needs them; when unsure, use `## Load on demand`.

Every `## Skills` / `## Load on demand` entry carries `stages:`, `skill:` and `path:` (copy `path` from the inventory row: project-relative for project skills, absolute for plugin skills). Every suggestion carries `stages:`, `requested:` and `install: catalog add <name>`. Respect the budget written at the top of the block. Keep the lists you will need for the hand-off (Step 3.2 of `/mi-apply-impact`): requested not-skills, requested not-found, broken, held back for dependencies (`requested: journal` only), and selected skills shadowed by a personal `~/.claude/skills/<name>` copy (check with `[[ -d ~/.claude/skills/<name> ]]`).

Write the entries **only between the `<!-- auto:start -->` and `<!-- auto:end -->` markers** in the template.

```bash
requirements_id="$($CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh get \
  "$dest" id)"
config_dest="$data_root/workflow-stream/$active_feature/blueprints/current/config.md"
# Resolve the cumulative lessons-learned file (written by /mi-analyze-review's
# apply step). config.md references it by path so the planning/implementation
# chains read it before writing code. When the file does not exist yet, the
# section records "(none yet)" so the structure stays stable.
lessons_path="$($CLAUDE_PLUGIN_ROOT/scripts/lessons.sh path)"
if [[ -f "$lessons_path" ]]; then lessons_token="$lessons_path"; else lessons_token="(none yet)"; fi
$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh init config "$config_dest" \
  "REQUIREMENTS_ID=$requirements_id" \
  "LESSONS_LEARNED_PATH=$lessons_token"
```

The `LESSONS_LEARNED_PATH` token fills the template's `## Lessons learned`
section — a single fixed pointer outside the auto-block entry budget. The
planning and implementation chains read that file (when its path is real) to
avoid repeating mistakes flagged in earlier PR reviews.

Then, using Edit, replace the auto-section placeholder with the selected skill entries. If `config.md` already exists from a prior run (e.g., the inspector aborted and restarted `mi-apply-impact` for the same feature without rotating), preserve content below the `## GIT BRANCH` heading AND below the `## Inspector Additions` heading — only the auto block is overwritten. (This is a same-cycle re-run case. For mid-cycle preservation across rotations, see `commands/mi-update-blueprint.md` Step 4d, which calls `blueprints.sh preserve-inspector-sections`.)

**Pre-fill `## GIT BRANCH` if possible.** Immediately after writing the auto block, check the current HEAD:

```bash
head_branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")"
completed_branches="$("$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get-top 'completed-branches[]' 2>/dev/null || true)"
if [[ -n "$head_branch" ]] && printf '%s\n' "$completed_branches" | grep -qxF -- "$head_branch"; then
  head_branch=""   # a previous feature's branch — never pre-fill it (all modes)
fi
```

If `head_branch` is non-empty and is NOT `main`, `master`, or `HEAD` (detached) — AND the inspector hasn't already filled the `## GIT BRANCH` section (e.g., from a prior run) — write `head_branch` as the bare line under the heading, above the commented placeholder. This is a convenience default; the inspector can edit it before advancing to stage 3.

The pre-fill is skipped when HEAD is a branch a previous feature of this cycle finished on (`completed-branches`), so a queued feature never inherits the previous feature's branch; stage 3 then asks (or, in auto mode, creates a stacked branch).

If HEAD is `main`/`master`/detached, leave the section unfilled — `/mi-plan-implementation` will prompt the inspector at stage 3.

## Step B.5 — Auto-review

After writing `config.md` and before generating diagrams, `mi-apply-impact` auto-invokes `/mi-blueprint-review codex 3 5` against the newly-written `requirements.md`. This is a quality gate using an external coding agent (Codex by default) as the reviewer; the millwright (Claude) is the fixer. Findings live inline in `requirements.md` as `<!-- REVIEW-FINDING -->` comments; resolved ones are cleaned up automatically. See `docs/blueprints-review/plan.md` for the full design.

If the codex MCP server is unavailable, the review is skipped and a warning is printed. The rest of stage 2 continues normally.

## Step B.6 — Drift surfacing

If the review rewrote `requirements.md`, `mi-apply-impact` diffs it against the active cycle's `summary.md` and `todo-list.md` and surfaces a heads-up message. The millwright does not auto-edit either file. The inspector reads the heads-up, optionally edits, and proceeds.

## Step C — Generate requirement-level diagrams (AI work)

**Express mode.** When `"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get feature-mode` prints `express`, skip all of Step C: no C.0 prompt, no C.1 `blueprint-diagrammer` spawn, no C.2 `diagrams/README.md`. `blueprints/current/diagrams/` stays without `.puml` files and README. `/mi-apply-impact` Step 1 has already recorded the `blueprint diagrams → skip` answer, and `diagram-prompt` is left as it is. Check `feature-mode`, never `auto.sh is-on` — auto mode reaches C.0 with `diagram-prompt=auto` and renders the set. For any other value, continue below unchanged.

### Step C.0 — Per-event diagram prompt (stage 2)

Read the diagram-prompt setting:

```bash
diagram_prompt="$($CLAUDE_PLUGIN_ROOT/scripts/progress.sh get diagram-prompt 2>/dev/null || echo 'prompt')"
```

If `diagram_prompt=auto`, skip the prompt and proceed directly to Step C.1 (diagram generation). The inspector opted into auto-generation earlier in this feature's workflow.

If `diagram_prompt=prompt`, ask the inspector:

> "Stage 2 is about to generate blueprint diagrams for `<active_feature>`. Stage-2 approval requires diagrams (use-case + supporting set), so this step is mandatory. Reply:
>   - `y` — generate `.puml` source files now (delegated to a fresh sub-agent; ~30s).
>   - `auto` — generate, and don't ask again for diagrams during the rest of this feature's workflow (resets when the next feature activates)."

The `n` option is intentionally absent. Stage-2 approval requires the blueprint diagram set (`scripts/blueprints.sh check-current` enforces this), so silently allowing `n` would strand the workflow. If the inspector wants to defer, they should run `/mi-abort-workflow` rather than land a partial blueprint.

Wait for the reply. Branch:

- **`y`** — proceed to Step C.1.
- **`auto`** — persist the preference, then proceed to Step C.1:
  ```bash
  $CLAUDE_PLUGIN_ROOT/scripts/progress.sh set "diagram-prompt=auto"
  ```

### Step C.1 — Render diagrams (delegated to a fresh sub-agent)

**Delegate the diagram framing + render pass to a fresh sub-agent.** Same context-isolation rationale as Step A: framing the stage-2 diagram set requires reading the cycle's `requirements.md` Goals, the per-item findings in `grounding-report.md`, and a minimal HEAD codebase scan to identify pre-existing system elements. Doing those reads in main accumulates them across the rest of the workflow; doing them inside a fresh sub-agent keeps the reads disposable and main only sees the return summary.

**Spawn the sub-agent.** Invoke `Agent` with `subagent_type: millwright-inspector-development-machine:blueprint-diagrammer`. Compose the prompt from the template below. Substitute `<placeholder>` literals with concrete values from the caller context (`<active_feature>`, `<requirements_path>`, `<grounding_report_path>`, `<diagrams_dir>`, `<diagram_rendering>`).

Sub-agent prompt template:

```
You are a fresh sub-agent invoked from `mi-apply-impact` Step C to frame and render the stage-2 blueprint diagram set for the "<active_feature>" feature. Your context is isolated from the main session — main does not see your tool calls, only your final return summary.

**Required first reads:**

1. <requirements_path> — read `## Goals (this cycle)` to identify the significant end-to-end flows and the new functionality this cycle delivers.
2. <grounding_report_path> — read frontmatter `seam-classification` (drives the optional structural-diagram decision) AND `## Per-item findings` (per-item seam, pre-existing components, cycle flavor — drives the legend wording for each diagram).

**Output destination:** write `.puml` source files into <diagrams_dir>. Do NOT write README.md (main writes that after you return).

**Diagram set caps** (per `docs/millwright-inspector-project.md` § "Diagram conventions"):

- **Mandatory**: one `use-case-<feature>.puml` use-case diagram.
- **Conditional**: one `sequence-<flow>.puml` per significant end-to-end flow from the Goals items, targeting 2–3 total per feature. Render 1 only when the feature genuinely has a single significant flow; **never render more than 3** (if more than 3 candidates exist, pick the most diff-worthy and describe the rest in the Goals prose; if you find yourself wanting 4+, surface a decomposition request under `Findings / risks`).
- **Optional, at most one**: either a `class-<domain>.puml` OR a `component-<subject>.puml`, never both. Fires only when seam-classification is `backend` or `mixed` AND the content threshold is met:
  - **Class** when the feature introduces 3+ new domain classes/modules with non-trivial relationships (inheritance, composition with shared lifecycle, bidirectional association, or branching dependency graph).
  - **Component** when the feature introduces 3+ new components/modules with non-trivial dependencies (fan-out, fan-in, cross-bucket dependency, or multiple inbound callers) but isn't class-heavy enough for a class diagram.
  - **Linear chains do not qualify.** A `controller → service → repo` topology is not "non-trivial" regardless of how many modules it touches; skip the optional slot.
  - **One-sentence test.** Before rendering, write a one-sentence purpose for the diagram beyond the filename. If you can't articulate the value, skip.
  - **Skip for `frontend` or `infra` seams.**

**Existing-vs-new framing.** Stage-2 baseline: `existing` = the current HEAD codebase (read minimally to identify pre-existing system elements the new work integrates with — do not survey the whole repo); `new` = the additions sketched by the Goals items. Apply the canonical blue/green convention:

- pre-existing inside `box "Existing system" #D6EAF8 … end box` (sequence) or `package "Existing" #D6EAF8 { … }` (class / use-case / component); blue arrows `A -[#3498DB]-> B`; `#D6EAF8` activations.
- new inside `box "New" #D4EDDA … end box` or `package "New" #D4EDDA { … }`; green arrows `C -[#27AE60]-> D`; `#D4EDDA` activations.
- Every diagram carries the standard legend block. Right-column wording shifts with the per-item cycle flavor read from `grounding-report.md`:
  - `greenfield` → "pre-existing context" / "to be implemented".
  - `bugfix` → "current (wrong) behavior" / "corrected behavior".
  - `improvement` → "current capability" / "improved capability".
- If the grounding pass found no existing seams for a given diagram (greenfield bootstrap with empty seam), the blue `Existing` block is empty or omitted — render only the green elements and note "no pre-existing context" in the legend.

**Render gate.** Read `<diagram_rendering>` (passed in from main; the `.active.diagram-rendering` field). When `diagram-rendering=never` (the default for >99% of cycles), output ONLY the `.puml` source files via the PlantUML MCP — do NOT produce `.svg` or `.png`. Render `.svg` only when `diagram-rendering=on-request`.

**Bounding rules:** the HEAD codebase read is for grounding the existing-side of each diagram, NOT for re-doing Step A's work. Cap reads at ≤ 3 files per diagram subject; prefer symbol-search over whole-file reads; skip generated/vendor/lock/build artefacts.

---

Required return shape — return ONLY this structure. Do not narrate intermediate steps:

Result: success | partial | blocked
Artifacts changed:
- <path>: <one-line purpose>
Commits:
- <sha>: <commit subject>  (likely empty — diagrams aren't committed by you)
Findings / risks:
- <short bullet, optional — surface decomposition signals or missing-context notes>
Main should read:
- <path>: <reason>  (likely empty — main reads the diagrams folder directly)

Total return must fit under ~1k tokens.
```

**Receive the sub-agent return.** Main now resumes Step C.1's downstream work: validate that `<diagrams_dir>` contains the expected `.puml` files (at minimum the mandatory `use-case-<feature>.puml`) and proceed to write the README below. If the sub-agent returned `Result: blocked` or the expected files are missing, surface the failure to the inspector and stop — do not silently advance.

**Cross-stage convention reference.** The blue/green visual rules are identical to stage 4's; the canonical PlantUML snippets live in `commands/mi-generate-implementation-diagrams.md` § "Existing-vs-new convention". Stage-2 and stage-4 share the convention so the inspector diffs equivalent diagrams with one visual vocabulary — the green set in the stage-2 diagram is what was planned, the green set in the matching stage-4 diagram is what was actually built; matching subjects (same `<type>-<subject>.puml` filename) make the comparison direct.

**Step C.2 — Write `diagrams/README.md` (main).** With the `.puml` files in place, write a `diagrams/README.md` with the `requirements-id` back-reference and a listing of all diagrams. Generate a fresh `id:` UUID for the README via `scripts/uuid.sh` and write it alongside `requirements-id`:

```bash
diagrams_readme="$data_root/workflow-stream/$active_feature/blueprints/current/diagrams/README.md"
drmd_id="$($CLAUDE_PLUGIN_ROOT/scripts/uuid.sh)"
cat > "$diagrams_readme" <<EOF
---
id: $drmd_id
requirements-id: $requirements_id
---

# Diagrams

(one-line description per .puml file in this folder)
EOF
$CLAUDE_PLUGIN_ROOT/scripts/frontmatter.sh validate "$diagrams_readme" diagrams-readme-blueprint >/dev/null
```

This satisfies `blueprints.sh check-current`'s requirement that the README validate against `diagrams-readme-blueprint` with a matching `requirements-id`. The `id:` field follows Rule 2 of the workflow spec.

<p align="center">
  <img src="./mi-logo.svg" alt="Millwright Inspector logo" width="200">
</p>

# millwright-inspector-development-machine

An agentic workflow system for Claude Code where an AI "millwright" writes all the code and a human "inspector" reviews each stage's output. The workflow produces an auditable trail of requirements, specs, plans, diagrams, and reviews for every feature.

See [`docs/millwright-inspector-project.md`](./docs/millwright-inspector-project.md) for the full specification and [`docs/diagrams/workflow-sequence.svg`](./docs/diagrams/workflow-sequence.svg) for the end-to-end sequence diagram.

## Installation

The plugin does not declare `superpowers` as a hard Claude Code dependency — if it did, Claude Code would refuse to load the plugin before `/mi-init` had a chance to prompt you. Instead, `/mi-init` detects everything missing (including the superpowers plugin) on first run and asks to install.

Two ways to load the plugin:

### Local dev (iterating on plugin source)

```bash
claude --plugin-dir /absolute/path/to/millwright-inspector-development-machine
```

Edits to the source are picked up by `/reload-plugins` — no reinstall.

### Marketplace install (end-user)

Run these in Claude Code:

```
/plugin marketplace add Eminakkoc/Millwright-Inspector-Development-Machine
/plugin install millwright-inspector-development-machine@millwright-inspector
/reload-plugins
```

`/plugin marketplace add` takes the GitHub `owner/repo` shorthand for any public
repo; the marketplace name (`millwright-inspector`) and plugin name come from
[`.claude-plugin/marketplace.json`](./.claude-plugin/marketplace.json). You can
also run `/plugin` on its own for an interactive browse-and-install menu.

Plugin commands are namespaced — invoke them as
`/millwright-inspector-development-machine:mi-<command>`, or type
`/mi-<command>` and pick the match from the slash-command menu.

Either way, after the plugin loads run `/mi-init` once — it installs any missing CLI deps (yq, pyyaml, etc.) after a single y/n, shows you the `/plugin marketplace add` + `/plugin install` commands for superpowers (can't auto-run those from Bash), and scaffolds the `millwright-inspector/` workspace folders.

On first run, the plugin creates a `millwright-inspector/` folder at your project root for workflow data (journal, quest, workflow-stream, scriptorium). This location is configurable via `userConfig.data_root` when you enable the plugin.

## Requirements

- **Claude Code** ≥ 2.1.110 (required for plugin dependency resolution).
- **Python 3.8+** with **`pyyaml`** and **`jsonschema`** — the scripts run Python through one resolver (`python3`, or on Windows `python` / `py -3`). Install both via `python3 -m pip install --user pyyaml jsonschema` (Windows: `py -3 -m pip install --user pyyaml jsonschema`); every workflow file the plugin writes is checked against its schema.
- **A bash or zsh shell for Claude Code's Bash tool.** macOS and Linux have one; on Windows it is Git Bash (see below). The command blocks run the same in bash and zsh.
- **`yq`** on your PATH — used by scripts to read/write YAML frontmatter. Install via `brew install yq` or equivalent (Windows: `winget install -e --id MikeFarah.yq`).
- **`plantuml-mcp-server`** on your PATH — used to render diagrams. The plugin auto-configures it as an MCP server on enable, but you must install the binary yourself (e.g., `npm install -g plantuml-mcp-server`; it needs Node.js and a Java runtime — on Windows `winget install -e --id OpenJS.NodeJS.LTS` and `winget install -e --id EclipseAdoptium.Temurin.21.JRE`).
- **`codex`** CLI (optional) — the blueprint reviewer. The plugin runs it headless through `codex exec` (`scripts/codex-review.sh`); install it and run `codex login` once. No MCP server is needed: codex-cli 0.154.0 removed `codex mcp-server`, and since v1.8.0 the plugin no longer registers one. Without codex, `/mi-run` asks whether to run this cycle's blueprint reviews on Claude instead (headless `claude -p`, read-only, model `$MI_REVIEW_CLAUDE_MODEL`, default `opus`); the review commands ask the same if codex disappears mid-cycle. Claude reviewing a Claude-written blueprint is not an independent second opinion, so codex stays the default.
- **`ajv-cli`** (optional) — validates workflow files instead of the Python `jsonschema` module when it is on your PATH. Install via `npm install -g ajv-cli`.
- **Superpowers plugin** (or local skill equivalents) — provides the `brainstorming`, `writing-plans`, `executing-plans`, `subagent-driven-development`, and `finishing-a-development-branch` skills that stage 3 hands control to. **Deliberately NOT declared as a Claude Code plugin dependency** — Claude Code's `dependencies` field is a hard load-time gate, and declaring it would prevent `millwright-inspector-development-machine` from loading before `/mi-init` could guide the install. `/mi-init` detects missing superpowers skills and prints the `/plugin marketplace add` + `/plugin install` commands for you to run (these cannot be auto-run from Bash). You can also satisfy the skills by dropping local `SKILL.md` files under `.claude/skills/<name>/` for each of the five skills.

### Windows

The plugin runs on native Windows through **Git for Windows** (Git Bash), and on **WSL**.

- **Native Windows needs Git for Windows.** With it, Claude Code's Bash tool, the plugin's hooks and the status line all run in Git Bash. Without it they fall back to PowerShell, and nothing in the plugin runs — `/mi-doctor` and `/mi-init` stop and say so. Install with `winget install -e --id Git.Git`, then restart Claude Code. The scripts are bash; there is no PowerShell port.
- **Python 3.8+.** The python.org installer (or `winget install -e --id Python.Python.3.13`) gives you `python` and `py`; the plugin finds either. If `python` opens the Microsoft Store, turn off `python.exe` and `python3.exe` under Settings → Apps → Advanced app settings → App execution aliases.
- **Installs go through winget.** `/mi-doctor` and `/mi-init` run `winget install -e --id <ID>` from Git Bash. Approve the administrator (UAC) prompt on your desktop if one appears. Windows does not refresh `PATH` for a running program, so restart Claude Code and run the command again afterwards.
- **If your company blocks `bash.exe`,** ask IT for an exception for Git for Windows, or use WSL. The plugin does not try to work around the block.
- **WSL:** clone the project inside the Linux file system (for example `~/code/<project>`), start `claude` there, and install the dependencies inside WSL with `apt`. A project under `/mnt/c/…` works but is very slow, and Windows-side (winget) tools are not used.
- **Upgrading from 1.12.0 or earlier on Windows:** remove and re-add the marketplace (`/plugin marketplace remove millwright-inspector`, then the `/plugin marketplace add` and `/plugin install` lines above). Older clones keep scripts with Windows line endings, which fail with `env: 'bash\r'`; `/mi-doctor` checks for this.
- **Shared quest folders** read the same on every OS: the plugin writes UTF-8 with LF, accepts CRLF when it reads, and `/mi-init` adds a `.gitattributes` to the data root.

### Optional companions (token-reduction)

These are detected by `/mi-doctor` but never required. The workflow runs identically without them; when present, specific commands auto-detect and take advantage.

- **`rtk`** (rtk-ai/rtk) — a pre-tool-use hook that filters verbose shell output (git diffs, test runs, logs) before it reaches Claude. Targets the exact kinds of commands the brainstorming review session and `/mi-generate-implementation-diagrams` run (`git diff <base>..HEAD`), plus everything the stage-3 brainstorming chain runs during execution. Real session-level savings. Install via `brew install rtk && rtk init -g`. No plugin-level integration — once installed, it applies session-wide.
- **`docling`** ([docling-project/docling](https://github.com/docling-project/docling)) — IBM's document converter. Powers `/mi-ingest`. Required only for formats that Claude Code's `Read` tool can't handle natively (`.docx`, `.pptx`, `.xlsx`, `.html`) or for PDFs over 20 pages (where `Read`'s per-call page cap would require cumbersome chunking). Ingest routes each journal file based on a recommendation the inspector confirms per-file in `/mi-run`: (a) docling-required files run through docling with `--image-export-mode referenced`; figures land in a `<stem>.images/` subfolder and the generated `.md` points at them, so the millwright reads the extracted text AND can open each figure natively when needed. (b) Short PDFs default to a native-read stub — a small `.md` that references the original PDF so the millwright opens it via `Read` during stage 1/2 (no preprocessing, no docling dependency needed for this case). (c) Standalone images (`.png`, `.jpg`, etc.) always go through a stub — docling's default image pipeline base64-wraps pixels and handles UI captures / diagrams poorly. Docling's picture-description (VLM) enrichment is intentionally disabled across the board — the millwright is already a VLM, so a second one describing figures for it would be redundant and lossy. **Skip this companion if your journal will only ever contain `.md`, `.txt`, short PDFs, and images** — `Read` covers all of those natively. Install via `pipx install docling` or `python3 -m pip install --user docling`. Pulls ML dependencies (torch, transformers) — first conversion may download a few hundred MB of models.

### Status line (opt-in, per-machine)

Run `/mi-init-status-bar` once per machine and Claude Code will show the current mi-workflow stage at the bottom of the window — `mi-workflow · <feature> · Stage <N> · <stage-name>` — refreshing on every Claude Code event. No hook, no token tracking, no sidecar. Outside an mi-workspace it prints nothing (the bar collapses cleanly). When auto mode is in force, the line gains an ` AUTO` suffix; in express mode, ` EXPRESS`. A mode switch made while a feature is active shows from the next todo item, when it takes effect.

The command writes a small wrapper at `.claude/mi-stage-info-bar.sh` (with the plugin's absolute path baked in — `$CLAUDE_PLUGIN_ROOT` is not expanded inside `statusLine.command`) and points your machine-local `.claude/settings.local.json` at it. The change takes effect on your next interaction with Claude Code (no restart needed).

`/mi-init` offers to wire this automatically at the end of the wizard. Re-run the standalone command on other machines, after resetting your settings, or after a marketplace plugin upgrade if the wrapper's fallback scan can't find the new install. Flags: `--user` writes to `~/.claude/`; `--project-shared` writes to the committed `.claude/settings.json` (warned — the wrapper's baked-in path is machine-specific).

### Side-quest sub-agent (mid-workflow Q&A)

`/mi-sidequest "<question>"` runs a mid-workflow question or small ask in an isolated sub-agent context so the question does not leak into the main orchestrator's context. The sub-agent reads workflow state from `progress.md` at spawn, classifies the question into one of three effort budgets (`quick` / `standard` / `deep`), and returns a focused answer plus a one-line continuity summary that main retains. Add `--write` to invoke the writable variant if the side-quest needs to edit source files — workflow artifacts under the resolved `data_root` remain read-only regardless. Refuses outside an active workflow.

Use this when you'd otherwise ask a multi-file question or request a small fix mid-stage and don't want the exploration footprint to accumulate in main's context for the rest of the cycle. Complements the clear-point gates (which flush context at stage boundaries) by handling the *between-gate* exploration cost. See [`docs/millwright-inspector-project.md`](./docs/millwright-inspector-project.md) §7.7 for the design.

## How to use

In the happy path, the inspector types just **three** slash commands across the entire workflow:

| Slash command | When | Purpose |
| --- | --- | --- |
| `/mi-init` | Once per workspace | First-run wizard — installs deps and scaffolds the data folders. |
| `/mi-run <folder1> [<folder2> ...] [--auto[=brainstorming\|direct\|auto]] [--express]` | Once per cycle | Creates a per-cycle subfolder under `quest/` (named after a date-prefixed slug derived from the journal folders) and generates the cycle's files inside it (`todo-list.md`, `summary.md`, `progress.md`, `queue-rationale.md`, and `reference.md` — a folder-link table tying the cycle to its source `journal/` folders and, later, its `workflow-stream/` feature folders). The top-level `quest/active.md` pointer tracks which subfolder is currently active; older subfolders are preserved across cycles as a permanent task archive. Pass `--archive-active` if a previous cycle is still in flight and you want to retire it without finishing. Pass `--auto` or `--express` to start the cycle in auto or express mode — not both. |
| `/mi-continue` | At every gate during the cycle | Universal advancement signal. Reads `progress.md`, dispatches to the right handler (Pre-flight, Approve, Resume, Inspector, Review-Resume), and auto-fires the next launcher when appropriate. |

Everything else — `/mi-apply-impact`, `/mi-plan-implementation`, `/mi-review`, `/mi-draw-diagrams`, `/mi-complete-workflow` — is **auto-fired by the millwright on the right `/mi-continue`**. You never type those.

You also reply to a handful of short prompts in chat (no slash commands):

- `brainstorming`, `direct` or `auto` (the millwright judges each feature's size) — planning-mode at stage 3 and review-mode at stage 6.
- A short reason or `continue` — at the post-implementation drift check (stage 4).
- `approve` — to end a brainstorming review session (stage 6).
- `y` or `n` — at the optional diagram refresh after the review session.

Plus you edit a few files directly:

- `journal/<topic>/*.md` `.txt` — author the raw inputs.
- the active cycle's `todo-list.md` (under `quest/<active-slug>/`; resolve via `bash $CLAUDE_PLUGIN_ROOT/scripts/quest.sh dir`) — mark items with `[x]` and add `(assignee)` tags.
- `blueprints/current/config.md` — fill `## GIT BRANCH`, optionally add prompts under `## Inspector Additions`.
- `implementation/inspector-review.md` — write findings (plain sentences are fine; the millwright canonicalizes them into `### IR-NNN` blocks).

### Optional commands (special cases)

These exist for non-happy-path situations; you don't need them in the normal flow:

| Command | When you'd use it |
| --- | --- |
| `/mi-ingest <folder>` / `scriptorium/<topic>` / `--file <path>` | Convert non-text journal files (PDF, DOCX, PPTX, XLSX, HTML, images) into sibling `.md` — or a scriptorium topic's, skipping its `v<N>/` archives and hidden folders. Images need no docling. Skip if your journal only ever contains `.md` and `.txt`. |
| `/mi-scriptorium <topic>` / `--continue` | Optional, before `/mi-run`: organize the raw notes in `scriptorium/<topic>/` into one `task.md`, refine it over review rounds, and publish it to `journal/<topic>/`. |
| `/mi-doctor` | Detailed dependency check with per-dep prompts. (Auto-invoked by `/mi-run` preflight.) |
| `/mi-draw-diagrams` | Manually re-render implementation diagrams. (Auto-fired during stage 4; manual is for recovery.) |
| `/mi-abort-workflow [--drop-feature=requeue]` | Safe-cancel an in-flight workflow. Preserves the blueprint; never touches git. (Use `/mi-complete-workflow` directly when the feature actually shipped — `--drop-feature=completed` was removed because it bypassed canonical stage-8 work.) |
| `/mi-resume-workflow` | Diagnostic — reads `progress.md` and recommends the next command. |
| `/mi-update-blueprint <reason>` | Mid-cycle blueprint refresh from implementation reality. |
| `/mi-update-todo-list <subcmd>` | Manual edits to `todo-list.md` (add / cancel / set-state). |
| `/mi-sidequest [--quick/--standard/--deep] [--write] "<question>"` | Run a mid-workflow question or small ask in an isolated sub-agent. Refuses outside an active workflow. |

### Stages at a glance

| Stage | What happens | Driver | Your action |
| ---: | --- | --- | --- |
| 0 | Journal populated | Inspector | Drop notes / transcripts / specs into `journal/<topic>/`. |
| 1 | Quest generated | `/mi-run` (inspector) | `/mi-run <folder...>` |
| 1.5 | Selection + ordering | Pre-flight Handler | Mark `[x] (assignee)` items in the cycle's `todo-list.md`; `/mi-continue` ×2. |
| 2 | Blueprint generated | `/mi-apply-impact` (auto) | Review `blueprints/current/`; edit `## GIT BRANCH` and `## Inspector Additions`; `/mi-continue`. |
| 3 | Implementation | brainstorming chain or direct | Pick `brainstorming` or `direct`; drive the chain (or watch direct work). |
| 4 | Implementation resumed | Resume Handler | `/mi-continue`; reply to drift check (`continue` or a reason). |
| 5 | Inspector review | Inspector | Edit `inspector-review.md` (or leave empty); `/mi-continue`. |
| 6 | Review session | `/mi-review` (auto) | Pick `brainstorming` or `direct`; drive the loop; `approve`. |
| 7 | Review completed | Review-Resume Handler | `/mi-continue`; optional diagram refresh (`y`/`n`). |
| 8 | Completion | `/mi-complete-workflow` (auto) | None — millwright closes out and loops to the next queued feature. |

After stage 8, if more features are queued, the millwright auto-fires `/mi-apply-impact` for the next one (back to stage 2). If the queue empties but `[ ] TODO` items remain, you're prompted to mark the next batch and `/mi-continue` (re-entering stage 1.5; the same per-cycle quest subfolder stays active). When everything is done — queue empty AND no `[ ] TODO` items left — `/mi-complete-workflow` archives the active-quest pointer (the cycle's subfolder under `quest/<slug>/` is preserved as a historical record), then run `/mi-run` again to start a new cycle.

For the full prose walkthrough with every nuance (preflight checks, ingest decision flow, stage-by-stage details), see [Quickstart](#quickstart) below or [`docs/millwright-inspector-project.md`](./docs/millwright-inspector-project.md).

## Auto mode

A cycle-wide switch that lets the millwright answer most stage 1.5–8 prompts itself, so the inspector isn't typing `brainstorming`, `y`, `approve`, and so on for every feature.

**Turning it on.** `/mi-run <folder1> [<folder2> ...] --auto` starts the cycle with auto mode already on. Mid-cycle, `/mi-auto on` / `/mi-auto off` flips it; `/mi-auto` with no argument prints the current state. A switch takes effect from the next todo item: each feature keeps the mode it started in, so switching while a feature is active prints `<mode> mode is on from the next todo item; <feature> finishes in <its mode> mode. Use /mi-abort-workflow to stop it now.` and leaves that feature as it was.

**One mode at a time.** A cycle runs in exactly one of three modes: default, auto or express. `/mi-express on` turns express on and auto off; `/mi-auto on` turns auto on and express off; turning either off leaves default mode. `/mi-express` with no argument prints the express state and, while a feature is active, the mode that feature runs in. `/mi-run … --express` starts a cycle in express mode, the way `--auto` starts one in auto mode; giving both prints the usage line and creates nothing.

**The mode prompt.** When you confirm the todo-item order at stage 1.5, the millwright also names the mode the cycle runs in: `Mode: **<mode>**`. A plain `/mi-continue` keeps it; `/mi-continue default`, `/mi-continue auto [brainstorming|direct|auto]` or `/mi-continue express` switches it before the first feature starts (a bare `auto` asks the planning-mode question first). In auto and express mode the proposed order is accepted for you, and the mode prompt is the cycle's one stop before the first feature. Todo items marked later in the cycle start without a stop in auto and express mode; in default mode their order prompt shows the mode prompt too.

**What express answers.** Express answers everything auto mode answers, and more: it approves its own blueprint at stage 2, keeps the first branch when `## GIT BRANCH` lists several, installs only the skills your journal asked for (and carries on, naming any that failed to install), and always implements in `direct` mode. It draws no diagrams: the blueprint has none and still counts as complete, a refresh after implementation draws none either, and stage 4 writes only the change summary of what was built, so every diagram question is answered `skip` or `n` and logged. After implementation it writes, runs and scores the manual tests itself, rebuilding a test plan that no longer matches the code instead of asking. There is no stage-5 review stop: the findings the tests and checks raised go straight to a `direct` fix session, which approves its own fixes without auto mode's approve guard. It never marks a finding `wontfix`; one it cannot fix stays open for you. Completion then runs as in the other modes, and the next queued item starts in express too. A failed precondition, such as uncommitted changes before a branch is created, still stops for you. Clear gates follow the plugin's `auto_clear` setting, as in auto mode; turning express on prints a reminder of that. The status line shows ` EXPRESS` while express is in force.

**Where express stops.** Express waits for you at exactly three points: (1) scope-expanding findings from the blueprint review at stage 2 — the same gate auto mode stops at; (2) the questions implementation recorded instead of asking (`DQ-NNN`, each with the assumption it carried on with), plus any open points from the end of the session, walked through once after the last commit; (3) findings still open after the review session. At each one you get one item per reply, laid out the same way: title, explanation, summary, example, impact, suggested fix and a suggested-fix example. Besides these, express halts only on a failed precondition and, while `auto_clear` is off, at the clear gates.

**Planning mode.** Every time you turn auto mode on, it asks which planning mode to use at stage 3: `brainstorming` (design questions first, then spec → plan → sub-agents) or `direct` (the millwright implements straight from the blueprint). Skip the question by naming it: `/mi-run … --auto=direct` or `/mi-auto on direct`. At each feature's stage-2 blueprint stop, the hand-off message names the mode stage 3 will use; reply `brainstorming` or `direct` there to change it for that feature only. In `direct` mode, auto mode follows the same end-of-chain rules as the brainstorming chain: blocking questions are deferred, open points are walked through at the end, and the workflow carries on with `/mi-continue` by itself.

**What you'll see.** Every auto-answered prompt prints one line, `auto: <prompt> → <answer>`, and appends a row to the audit ledger, then the workflow continues exactly as if you'd typed that reply yourself.

**What always stays manual.** These never auto-answer, in any mode: which todo items get selected, the mode prompt at a cycle's first order confirmation, approving the blueprint at stage 2, the blueprint-review scope gate inside `/mi-apply-impact`, the stage-3 launcher's never-auto-fire rule, the stage-2 review gate, the brainstorming design Q&A, picking a branch when `config.md` lists two or more candidates, the stage-5 review stop, and DTI Gate 1. Express mode is the exception for three of them: it approves its own blueprint, keeps the first listed branch and skips the stage-5 review stop (see **What express answers**). Anything you type yourself always wins over an auto answer.

**The `/clear` gates.** At the three points where the workflow recommends clearing context (stage 2→3, stage 5→6, stage 8→2), auto mode prints a short `auto: clear gate <gate> — type /clear, then /mi-continue` instead of the full recommendation and ends the turn. The plugin's clear-gate hook then runs `/clear` and `/mi-continue` for you, so the workflow carries on in a fresh context. With auto mode off the hook does the same for the manual "Recommended: type `/clear`, then `/mi-continue`" gates. The hook also reads "type `/clear`, and then `/mi-continue`" as a gate, and acts only while a quest cycle is active, so a gate sentence quoted outside a cycle (in a `/mi-scriptorium` walkthrough, say) leaves the session as it is. To type `/clear` yourself, for example to carry context over a gate, turn off the plugin's `auto_clear` setting.

**Ending the design conversation.** During the stage-3 brainstorming chain, typing `/mi-implement` ends the design Q&A (it counts as design approval) and hands off to a shared end-of-chain routine: write the spec, write the plan without an inspector review pass, implement with sub-agents, and — at the end — walk through any open points one at a time instead of leaving them for later. Works whether auto mode is on or off.

**Deferred questions.** Instead of stopping mid-implementation to ask something, the chain can record the question and the assumption it's proceeding under in `implementation/deferred-questions.md`. Answered entries marked `needs-finding` become findings automatically at Resume Step 6; anything still left open is listed at the stage-5 review stop and blocks auto-completion (both the no-findings path and the stage-6 approve guard), so nothing gets lost. In express mode they are walked through with you at the end of implementation instead, so they don't block completion; any still open are archived with the feature.

**Stacked feature branches.** When a feature starts from zero branch candidates, auto mode creates one for you straight off HEAD. If the next feature's base commit descends from the previous feature's branch and that branch is still unmerged, stage 8 prints `stacked: <branch> is based on <previous> (unmerged)` — e.g. `main → feat/a → feat/b`. Merge them in queue order, or merge the last branch in the stack to pull in everything underneath it.

## Quickstart

0. **First run: `/mi-init`.** One-prompt wizard — checks every dependency (CLI tools, Python modules, MCP server, skills), offers a single y/n to install everything missing at once, and scaffolds the `millwright-inspector/` data folders (`journal/`, `quest/`, `workflow-stream/`, `scriptorium/`). If you prefer per-dep prompts and a detailed JSON report, use `/mi-doctor` instead. `/mi-run` also runs the same dependency preflight automatically, so you can skip straight to step 2 if you're confident everything is already in place.
1. Populate `millwright-inspector/journal/` with any relevant resources (meeting transcripts, notes, spec documents) as `.md` or `.txt` files. `.md` files get `contributors:` and `date:` YAML frontmatter manually; `.txt` files have no metadata requirement and are read as plain content. PDFs, Word/PowerPoint/Excel docs, and images are also supported — drop them in the same folder and `/mi-run` will detect each one, recommend whether to route it through docling (required for DOCX/PPTX/XLSX and PDFs over 20 pages) or through a native-read stub (Claude's `Read` tool handles short PDFs directly; images go through a stub regardless because Claude is already a VLM), and ask per file. You can also convert ahead of time via `/mi-ingest <folder>` or per-file via `/mi-ingest --file <path>` / `/mi-ingest --stub <path>`. Originals stay in place for audit.
2. Run `/mi-run <folder1> [<folder2> ...]` — pass the journal sub-folder names you want this cycle to cover. Creates a per-cycle subfolder under `quest/` (named e.g. `2026-04-27-pricing-meeting+auth-rfc/`) and generates `todo-list.md`, `summary.md`, `progress.md`, and `reference.md` inside it from the content of the named folders only. `reference.md` is a folder-link table: it records the `id.md` UUIDs of the journal folders this cycle was built from, so the cycle stays linked to its sources even if a folder is renamed, and gets feature-folder links appended at stage 2. Each journal folder gets an `id.md` minted on first use. `progress.md` holds the feature queue, completed list, and the active feature's runtime state (null until stage 2 activates one). The top-level `quest/active.md` pointer is updated to reference the new subfolder; older subfolders from previous cycles are kept untouched as a permanent record. Branch selection happens per-feature at stage 2 via `blueprints/current/config.md`'s `## GIT BRANCH` section (pre-filled from HEAD if you're on a non-trunk branch; otherwise `/mi-plan-implementation` prompts you at stage 3). If a previous cycle is still active, pass `--archive-active` to retire it without finishing.
3. Open the cycle's `todo-list.md` (the `/mi-run` handoff message prints the path; you can also resolve it any time with `bash $CLAUDE_PLUGIN_ROOT/scripts/quest.sh dir`) and **mark the items you want implemented by putting an `x` in their checkbox AND adding your assignee name** between the checkbox and state word: `- [ ] TODO — ...` → `- [x] (emin) TODO — ...`. The `(assignee)` tag is optional on `[ ] TODO` lines (pre-assignment) but **required** on any `[x]` line — `todo.sh pend-selected` rejects unassigned selections and asks you to add names. No need to rewrite the `TODO`/`PENDING` state word. When you're done marking, type **`/mi-continue`** — the Pre-flight Handler promotes selections to PENDING, analyzes cross-feature dependencies, and proposes a queue order. Type `/mi-continue` once more to accept the proposal (or paste a custom order first) — the same reply answers the mode prompt shown beside it, so add `default`, `auto` or `express` to switch modes; the millwright then **auto-launches `/mi-apply-impact`** for the first feature.
4. For each feature, the workflow runs stages 2–8. Launcher commands are **auto-fired by the millwright** after the preceding inspector gate:
   - `/mi-apply-impact` (auto) — generates requirements + config + diagrams for review.
   - Type `/mi-continue` after reviewing the blueprints — this is the only gate before stage 3.
   - `/mi-plan-implementation` (auto, on approval) — asks you to pick a **planning-mode** (`brainstorming` or `direct`); `brainstorming` launches the chain in an isolated session, `direct` keeps implementation in the main session with `primer.md` as the required first read.
   - `/mi-continue` (manual) — resumes the workflow, generates implementation diagrams (with existing-vs-new framing) via `/mi-draw-diagrams`, hands off to the inspector for review.
   - (review loop) — inspector writes findings to `inspector-review.md` (**plain sentences are fine — the millwright canonicalizes them into `### IR-NNN` blocks before the review session starts**); the second `/mi-continue` invokes `/mi-review`, which asks you to pick a **review-mode** (`brainstorming` for an isolated session, `direct` to address findings in the main session). The inspector ends the session with `approve`, then types `/mi-continue` a third time to advance.
   - `/mi-complete-workflow` (auto, on review clean exit) — offers a diagram refresh first if review-loop commits exist, archives artifacts into `blueprints/history/`, advances the queue. **If the queue is empty but unmarked `[ ] TODO` items remain in the cycle's `todo-list.md`**, the workflow stops and asks you to mark the next batch (a third `/mi-continue` re-enters stage 1.5 via `progress.sh enqueue` without scrubbing the existing per-cycle quest subfolder). When the queue empties AND no `[ ] TODO` items remain, the cycle ends — `/mi-complete-workflow` archives `quest/active.md` (the per-cycle subfolder under `quest/<slug>/` is preserved as a historical record) and a fresh `/mi-run` can start a new cycle.

Inspector touchpoints per feature shrink to: `/mi-continue` ×2 at stage 1.5, `/mi-continue` after blueprint review, planning-mode pick, `/mi-continue` ×2 (or ×3 with findings), review-mode pick, optional diagram-refresh y/n, and optional edits to `inspector-review.md`. Launcher commands remain invokable manually for recovery (e.g. after `/mi-abort-workflow`).

See `docs/millwright-inspector-project.md` for the full stage-by-stage reference.

## Command list

| Command                      | Invocation | Purpose                                                                    |
| ---------------------------- | ---------- | -------------------------------------------------------------------------- |
| `/mi-init`                   | inspector   | First-run wizard: one-prompt dependency install + data-folder scaffolding. |
| `/mi-doctor`                 | inspector   | Detailed dependency check; per-dep install prompts and sudo handling.      |
| `/mi-ingest`                 | inspector   | Convert non-text journal files (PDF/DOCX/PPTX/XLSX/images) to sibling .md. |
| `/mi-scriptorium`            | inspector   | Organize, refine and publish a topic's raw inputs as a `journal/` folder for `/mi-run`. |
| `/mi-run`                    | inspector   | Generate quest files from `journal/`.                                      |
| `/mi-apply-impact`           | **auto**   | Generate `blueprints/current/` for the active feature.                     |
| `/mi-plan-implementation`    | **auto**   | Asks for `planning-mode` (brainstorming or direct), then launches the chosen path with `primer.md` as the required first read. |
| `/mi-continue`               | inspector   | Universal advancement signal — dispatches to pre-flight, approve, resume, inspector-review, or post-review handlers based on state. |
| `/mi-review`                 | internal   | Asks for `review-mode` (brainstorming or direct), then launches the chosen path against open findings; runs the fix-and-approval loop until the inspector types `approve`. |
| `/mi-draw-diagrams`          | inspector / **auto** | Render implementation diagrams from `base-commit..HEAD` into `implementation/diagrams/`. Auto-fired by the Resume Handler at stage 4 and (optionally) by the Review-Resume Handler at stage 6→7. |
| `/mi-generate-implementation-diagrams` | internal | Internal name — the body of `/mi-draw-diagrams --target=implementation`. Existing wiring keeps both names valid. |
| `/mi-complete-workflow`      | **auto**   | Archive and advance to next queued feature; or stop and ask for more TODO marks if the queue is empty but todos remain. |
| `/mi-abort-workflow`         | inspector   | Safely cancel an in-flight workflow; preserves blueprints.                 |
| `/mi-resume-workflow`        | inspector   | Diagnostic dispatcher: reads state and recommends next command.            |
| `/mi-update-blueprint`       | inspector   | Manually rotate + regenerate `blueprints/current/` with a reason.           |
| `/mi-update-todo-list`       | inspector   | Add / cancel / change state on todo items (state-machine safe).            |
| `/mi-sidequest`              | inspector   | Mid-workflow Q&A or small fix via an isolated side-quest sub-agent; `--write` for source edits. |
| `/mi-auto [on [brainstorming\|direct\|auto] \| off]` | inspector   | Turn auto mode on/off for the active cycle, or show its state (no argument). `on` asks for the stage-3 planning mode unless you name it, and turns express off. Takes effect from the next todo item. |
| `/mi-express [on \| off]`    | inspector   | Turn express mode on/off for the active cycle, or show its state (no argument). `on` turns auto off. Takes effect from the next todo item. |
| `/mi-implement`              | inspector   | Ends the stage-3 brainstorming design Q&A and hands off to spec → plan → sub-agent implementation under the auto-mode end-of-chain rules. |

**Blueprint review (v1.5.0+ token-reduction refit):**

- `/mi-blueprint-review-consistency <agent> <file> [--auto-iter N] [--reasoning-effort R]` — run a single whole-file consistency review. One codex session per loop; rounds 2+ resume it via `codex exec resume` (delta-only payloads).
- `/mi-blueprint-review-item <agent> <file>:<item-id> [--auto-iter N] [--reasoning-effort R]` — review a single item (or stateless content) as a `batch_size=1` run through the v1.5 orchestrator.
- `/mi-blueprint-review <agent> <file> [--auto-iter N] [--batch-size N] [--scope X] [--reasoning-effort R] [--concurrency N]` — v1.5 orchestrator: preflight + summary build (sibling `review-history.md`) → enumerate → per-batch review (parallel waves, session-continuation) → single consistency pass → persist to `review-history.md` → report. Auto-fires at stage 2 against `requirements.md`. Cuts token cost ~95% vs v1.2.x.

See [`docs/blueprint-review-token-reduction/plan.md`](docs/blueprint-review-token-reduction/plan.md) for the v1.5 design (and [`docs/blueprints-review/plan.md`](docs/blueprints-review/plan.md) for the v1.2.x prior art).

Commands marked **auto** are fired by the millwright on the preceding inspector gate (see the Quickstart). They remain invokable manually for recovery.

## Configuration

`userConfig` exposes a single setting:

- **`data_root`** (default: `millwright-inspector`) — where workflow data lives relative to project root. If you want workflow data hidden, set to `.millwright-inspector`. The Claude Code plugin runtime surfaces this value to the workflow scripts via the `CLAUDE_PLUGIN_USER_CONFIG_data_root` env var; you can also override it ad-hoc by exporting `MI_DATA_ROOT` in your shell (takes precedence over `userConfig.data_root`). All commands resolve the data root via `scripts/data-root.sh`, so paths shown in this README and the docs as `millwright-inspector/...` will be `<your-data-root>/...` if you've changed the setting.

## Safety

- `mi-abort-workflow` never touches git. Branches and commits remain the inspector's to manage.
- A PostToolUse hook validates YAML frontmatter on every write to workflow files and blocks malformed writes.
- Every generated file has a stable UUID in frontmatter plus typed reference fields for cross-linking; IDs are generated by `scripts/uuid.sh` (never by the AI directly) to eliminate hallucination.

## License

MIT — see [`LICENSE`](./LICENSE).

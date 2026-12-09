# Changelog

## 1.19.0 — Express mode

A third way to run a cycle. Express mode takes each feature from blueprint to completion by itself, and stops only where a decision is yours.

### Express mode

- **Turning it on.** `/mi-run <folders> --express` starts a cycle in express mode. `/mi-express on` / `off` switches it mid-cycle, and `/mi-express` alone shows the state. A cycle runs in exactly one mode (default, auto or express), so `/mi-express on` turns auto off and `/mi-auto on` turns express off. Giving both `--express` and `--auto` prints the usage line and creates nothing.
- **The mode prompt.** When you confirm the todo-item order at stage 1.5, the millwright names the cycle's mode (`Mode: **<mode>**`). `/mi-continue` keeps it. `/mi-continue default`, `/mi-continue auto [brainstorming|direct|auto]` or `/mi-continue express` switches it before the first feature starts.
- **What express answers.** Express answers everything auto mode answers, and more:
  - It approves its own blueprint.
  - It takes the first `## GIT BRANCH` candidate.
  - It installs only the skills your journal asked for.
  - It implements in `direct` mode.
  - After implementation it writes, runs and scores the manual tests itself. The findings go straight to a `direct` fix session that approves its own fixes. It never marks a finding `wontfix`; one it can't fix stays open for you.
- **No diagrams.** Express draws no blueprint or implementation diagrams. The blueprint still counts as complete, stage 4 writes only the change summary, and every diagram question is answered and logged.
- **Where express stops.** It stops at three points:
  - scope-expanding findings from the blueprint review;
  - the questions implementation recorded instead of asking, walked through once after the last commit;
  - findings still open after the review session.

  Each one shows a single item per reply, in a shared seven-part layout (`templates/walkthrough-format.md`). Express also stops on a failed precondition, and at clear gates while `auto_clear` is off.
- **Status line.** It shows ` EXPRESS` while express is in force, the way ` AUTO` shows auto mode.

### Mode switches and walkthroughs

- **Mode switches take effect from the next todo item**, in auto mode as well as express. A feature already running finishes in the mode it started in.
- **`/mi-blueprint-review` Phase E** walks through scope-expanding findings in the same seven-part layout, in every mode.

### Clear-gate hook

- **More gate wording.** The hook also reads "type `/clear`, and then `/mi-continue`" as a gate.
- **Only inside a cycle.** It acts only while a quest cycle is active. A gate sentence quoted outside a cycle (in a `/mi-scriptorium` walkthrough, say) leaves the session as it is.

### Fixes

- **Diagram seeding runs quietly on Linux.** The `.puml` seed step no longer uses `cp -n`, which GNU coreutils 9.x warns about. That warning failed the 1.18.0 Linux test run. `tests/shell-portability` now flags `cp -n` in any command block.

## 1.18.0 — Shell portability and argument fixes

Fixes for commands that ran differently on macOS and in zsh, and for commands that read their arguments wrongly.

- **Blueprint history is read correctly on macOS and in zsh.** The history lookups used a `sed` pattern that macOS `sed` doesn't support, so they found no versions. That kept `history-baseline-version` at 0, so the stage-4 drift check could take an older `spec-update` for this cycle's and skip the drift question. The recovery checks in `/mi-continue`, `/mi-complete-workflow` and `/mi-update-blueprint` now see finished versions too. A feature with no history yet no longer stops the block with `no matches found` in zsh.
- **Commands see their arguments.** `/mi-blueprint-review`, `/mi-blueprint-review-consistency`, `/mi-blueprint-review-item` and `/mi-abort-workflow` now load the arguments you type. `/mi-update-blueprint --reason-kind=spec-update <reason>` records the kind and the reason as given.
- **Free text is taken as typed.** An apostrophe, quote, backtick or `$( )` in `/mi-update-blueprint`'s reason or `/mi-blueprint-review-item`'s content is kept as plain text. A reason like "the API's shape changed" works.
- **The stage-5 summary counts every seeded failure once.** The `seeded S/F failures` figure on the manual-test summary line now counts failures in every block, not just the last one.
- **The manual-test plan renders.** `/mi-manual-test-plan` Step 5 creates the plan with its frontmatter values and then fills each section, so the template's placeholders no longer stop it.
- **The change-summary gate names the cause.** When `/mi-manual-test-plan` refuses, it now says whether `change-summary.md` is stale or missing, rather than "exited 0".
- **The `/effort xhigh` suggestion fires only for greenfield work.** The grounding report's guide comment no longer counts as a greenfield item.
- **Doc pointers lead somewhere.** Commands, scripts, schemas and templates now point at the project-doc section or command step that holds each rule, replacing seven design plans that had been merged into `docs/millwright-inspector-project.md`. `/mi-doctor`'s hints for missing plugin files now say to reinstall the plugin.
- **New checks keep these fixed.** `tests/shell-portability` checks every command block for unsupported `sed` patterns, loops over file patterns, unbraced `$N` argument references, argument text in comments and `$?` read inside `if !`. It runs the history helpers and argument parsing in bash and zsh. `tests/lint` checks that every cited `docs/*.md` file exists.

## 1.17.1 — Scriptorium review fixes

Fixes from the scriptorium test runs.

- **One answer settles a contradiction.** When two sections of `task.md` contradict each other, the section review's fix now edits both of them. Before, it changed only the reviewed section, so the consistency review raised the same contradiction a second time.
- **Skipped stays skipped.** Reviewers now also read the earlier rounds' archived `v<N>/findings.md`. A finding you skipped in an earlier round isn't raised again, unless the text it was about has changed since.
- **One rename question at a time.** When your own `task.md` and `findings.md` both need new names, `/mi-scriptorium` now asks about one file per reply and doesn't make up default names.
- **Readable names.** `frontmatter.sh set` now writes letters such as "ë" as they are, so a published topic's contributors read "Zoë", not `"Zo\xEB"`.
- **Placeholder wording.** The placeholder `/mi-ingest` writes next to an image or a directly-read PDF no longer calls itself a journal entry read at stage 1 or 2. It now fits scriptorium topics too.
- **Full `--help`.** `ingest.sh --help` prints its whole comment header again. 1.17.0 grew the header past the fixed line range, which cut off the Idempotency paragraph.
- **Reviewer rules match practice.** A reviewer's edit may now match part of a line, as long as the text appears exactly once in the file. Findings may be recorded with any tool, not only Edit.

## 1.17.0 — Scriptorium: refine a topic before the cycle

### `/mi-scriptorium` — a refined topic brief from raw inputs

Drop a topic's raw material (meeting notes, transcripts, screenshots, PDFs) into `scriptorium/<topic>/` and run `/mi-scriptorium <topic>`. The millwright organizes it into one `task.md` with a Goal, Cross-cutting constraints, Out-of-scope and one `## Feature: <name>` section per feature.

- `/mi-scriptorium <topic> --continue` runs another round. Each round moves the previous inputs, `task.md` and findings into a `v<N>/` folder, merges anything new, and reviews the brief again.
- Each round reviews every section with a fresh read-only reviewer, then the whole file with a consistency reviewer. You are walked through each finding one at a time (`apply`, `skip` or `edit`); obvious wording fixes are applied for you afterwards. Every outcome is recorded in `findings.md`, and a problem you already answered is not raised again from another section.
- A feature section with more than 7 separate requirements gets a suggestion to split it in two.
- When you're done, the command publishes the brief to `journal/<name>/task.md`, ready for `/mi-run`. The topic folder stays, so you can refine and publish again later.

### `/mi-run` keeps a published topic's features as named

- A selected journal folder whose `task.md` was published by `/mi-scriptorium` gives the cycle exactly its features, with the same names in the same order.
- Plain journal folders selected alongside it can add items or new features, but never rename, merge or split a scriptorium feature.
- A name that clashes with an existing feature folder becomes `<name>-2` (the first free number), and the hand-off says so. Two selected topics declaring the same feature stop the run before anything is written.
- With no published topic selected, `/mi-run` behaves exactly as before.

### Setup and ingest

- `/mi-init` creates `scriptorium/` beside `journal/`, `quest/` and `workflow-stream/`.
- `/mi-ingest "scriptorium/<topic>"` converts a topic's non-text files. It skips the `v<N>/` archives, hidden folders and extracted `*.images/`, and refuses a `task.*` or `findings.*` at the top of the topic (their `.md` names belong to `/mi-scriptorium`). Quote the path when the topic name has a space.
- `/mi-ingest` now offers to install docling only when a document (PDF, Word, slides, spreadsheet, HTML) is in scope. A folder of screenshots or whiteboard photos never meets the install prompt.

### Fixes

- `/mi-run`'s Step 2 duplicate check, Step 2.5 folder tally and PDF page count no longer break when you pass several folders. Claude Code replaces `$1`, `$2`… in a command's text with your arguments, `awk` programs included; they now read fields as `$(NF-1)` / `$NF`.
- The cycle's feature-test item now ends `IMPLEMENTED`. The entry sequence never ran the step that moves an item to `IMPLEMENTING`, so completion found nothing to finish and the item stayed `PENDING`.

## 1.16.0 — The millwright suggests the planning mode

- At stage 3 the millwright judges the feature's size (item and Goals count, seams and files touched, contract changes, regression risks, open design decisions) and names a suggested planning mode in the prompt. Reply `ok` to keep it, or `brainstorming` / `direct` to override.
- Auto mode takes a third choice, `auto` (`/mi-run --auto=auto`, `/mi-auto on auto`, or the one-line question): the millwright makes the same judgement per feature, shows it at the stage-2 blueprint stop with its reason, and you can still reply `brainstorming` or `direct` to change it.
- The brainstorming chain's primer now tells the skill to ask each design question with `AskUserQuestion` (2–4 options, recommended first, multi-select when answers aren't exclusive).

## 1.15.1 — Clear gates always continue

The clear-gate hook runs `/clear` and then `/mi-continue` at every gate, auto mode or not. It no longer asks `auto.sh is-on`, which read the wrong folder whenever the plugin's `data_root` setting differed from the project's, so a gate in auto mode only cleared.

## 1.15.0 — Clear gates clear themselves; stop summaries; scope proposals one at a time

### Clear gates clear themselves

A clear gate used to stop and ask you to type `/clear`. Claude Code runs built-in commands only for text you type, so the millwright could print the instruction but not follow it. A small hook now follows it for you.

- `hooks/clear-gate.ts` reads the end of each main-loop turn. When the last lines read "type `/clear`, then `/mi-continue`" (all three gates: stage 2 to 3, stage 5 to 6, stage 8 to 2), it runs the built-in `/clear` half a second later.
- **Auto mode on:** the hook also runs `/mi-continue`, so the workflow carries on without you. The gate line `auto: clear gate <gate> — type /clear, then /mi-continue` says so on its own; when the final message restates the gate in its own words instead, the hook asks the workflow: `scripts/auto.sh is-on`, run with `bash` from the session's folder and with the plugin's `data_root` setting. When that check can't run, the gate only clears.
- **Auto mode off:** the hook only clears. You still type `/mi-continue` yourself, so you can read the gate's message first.
- An answer that quotes the gate earlier and then goes on, a sub-agent's turn and an interrupted turn are left alone.
- New plugin setting `auto_clear` (default on). Turn it off to type `/clear` yourself, which is the way to carry context over a gate, as the manual gates allow.
- Needs a Claude Code build with plugin hook modules (`hooks/hooks.json` `modules`). Tests: `hooks/clear-gate.test.ts` (`claude plugin test .`).

### Stop summaries: the two stops end with their numbers

The two stops every feature makes, the blueprint stop (stage 2) and the inspector review stop (stage 5), now end with one sentence of numbers, in auto and manual mode alike. It comes after everything the stop already prints, so you can see at a glance where the feature stands.

- Blueprint stop, for example:

  > **Summary:** Stage 2 of 8 (blueprint) for `invoice-export`, feature 2 of 3: the review checked 8 requirements and fixed 9 findings, 3 findings are still open (1 critical, 2 medium), 2 scope proposals were declined, and 1 suggested skill is waiting for your OK.

- Review stop, for example:

  > **Summary:** Stage 5 of 8 (inspector review) for `invoice-export`, feature 2 of 3: 11 commits, 18 test scenarios run (15 passed, 2 failed, 1 skipped), 3 findings waiting (2 from the failed tests, 1 from the conventions review), 0 fixed so far, and 1 of 3 deferred questions still open.

  With nothing waiting, it ends "0 findings are open, so an empty review completes the feature."
- New `scripts/stop-summary.sh blueprint|review` writes the sentence from the workflow's own files. Read-only, and it exits 0 whatever it finds, so a missing file only drops its part of the sentence. The feature-test entry gets "the whole-cycle test after N finished features" and a count of deferred test scenarios still without a verdict.
- The review summary ends every message that hands you `inspector-review.md`: the manual-test runner's hand-off (and its `--seed-only` recovery), auto mode's review-stop line, the "skip testing" reply at the stage-5 hand-off, and the plan command's skip, keep and defer replies.
- The blueprint review now records what it fixed. The batch and consistency reviewers report `fixed: <N>` (findings they resolved and removed), and Phase F passes the run's numbers to `persist-findings --items N --fixed N`. They land in `review-history.md` as the new optional fields `last-review-items` and `last-review-fixed`. Scope proposals you approve at the Phase E gate count as fixed too.
- Tests: new `tests/stop-summary/run.sh`.

### The scope-expansion gate is a walkthrough

When the blueprint review's Phase E finds proposals that would add new scope, it no longer shows them as one compact list with a single `none` / `all` / ids / `keep` prompt. It walks you through them, one finding per reply.

- The first reply gives the count and the run's growth line, then the first finding in seven parts: title, a plain explanation, a one-sentence summary, an example, the impact a person would notice, the suggested fix, and a before/after of the `requirements.md` change.
- Each finding ends with its own question: `apply`, `decline` (the default, also `next`) or `keep`. `apply rest` / `decline rest` answers every one still to come. A question or a bare `yes` is answered, and the same finding is asked again.
- After the last answer the review carries on (apply, persist, report) as before. What a decision does is unchanged: applied fixes are written in, declined ones are recorded so later reviews don't re-propose them, kept ones come back next time, and a run that can't ask applies nothing.
- Same walkthrough in `/mi-blueprint-review-item` and `/mi-blueprint-review-consistency`.

## 1.14.0 — Auto mode asks for the planning mode

Auto mode used to answer stage 3's planning-mode prompt with `brainstorming` every time. Now you choose.

- Turning auto mode on asks which planning mode it should use: `brainstorming` (design questions first, then spec → plan → sub-agents) or `direct` (the millwright implements straight from the blueprint). `/mi-run … --auto=direct` and `/mi-auto on direct` name it up front; a bare `--auto` or `/mi-auto on` asks. `auto.sh switch on` refuses without it and stores it as the new top-level `auto-planning-mode` field.
- `/mi-run --auto` turns auto mode on with `auto.sh switch on <planning-mode>` right after `init`, instead of `progress.sh init --auto`, so the mode is always recorded.
- At each feature's stage-2 blueprint stop, right after the diagrams, the hand-off message names the planning mode stage 3 will use. Reply `brainstorming` or `direct` to change it for that feature; `/mi-continue` still approves the blueprint.
- New `auto.sh planning-mode` prints the mode stage 3 uses: the feature's own pick, then the auto-mode choice, then `brainstorming` for a cycle that stored none. `/mi-auto` with no argument shows it.
- In auto mode, `direct` follows the same end-of-chain rules as the brainstorming chain (`templates/auto-mode-chain-rules.md`): blocking questions are deferred, open points are walked through at the end, and the workflow carries on with `/mi-continue` by itself. The "switch to brainstorming?" question becomes an `auto: warning` line.

## 1.13.1 — jsonschema required; Windows fixes from the first Windows CI run

The first CI run of 1.13.0 on `windows-latest` failed. Most failures were not Windows-specific: the Windows job ran without a JSON Schema validator, and the plugin's last-resort validator was broken on every OS.

- **The Python `jsonschema` module is now required.** Without `ajv-cli` or `jsonschema`, a structural fallback checked workflow files, and it rejected valid ones: `active: null` between features and empty lists such as `queue: []` read as missing fields, so starting a cycle failed (broken since at least 1.12.0). The fallback is gone. With neither validator, validation stops and points at `/mi-doctor`, which now lists `jsonschema` as required: `python3 -m pip install --user jsonschema` (Windows: `py -3 -m pip install --user jsonschema`). `ajv-cli` stays optional.
- `skills.sh` on Windows: paths print with `/` (`inventory`, `brief`, `entries`), `catalog-files` finds the catalog lock file, and the `catalog` CLI and tools installed as Git Bash scripts are found and run through Git Bash.
- `/mi-conventions-review` on Windows: the state path and the `entries.tsv` paths it writes use `/` instead of a `C:/…\tmp\…` mix.
- CI installs `jsonschema` on both jobs and `ajv-cli` only on Linux, so Windows checks through `jsonschema` and Linux through `ajv`.
- Tests that wrote Git Bash paths (`/c/…`, `/tmp/…`) into files or expected output now use the `C:/…` form Windows programs read, set `USERPROFILE` next to `HOME` (Windows Python expands `~` from it), and the smoke test reads bytes to find CRs.

## 1.13.0 — Windows support

The plugin runs on native Windows through Git for Windows (Git Bash), and on WSL with the project inside the Linux file system. A quest folder written on Windows reads the same on a Mac and the other way round. macOS and Linux behave as before.

**Windows users upgrading from an earlier version: remove and re-add the marketplace** (`/plugin marketplace remove millwright-inspector`, then `/plugin marketplace add Eminakkoc/Millwright-Inspector-Development-Machine` and `/plugin install millwright-inspector-development-machine@millwright-inspector`). A pull does not rewrite files it leaves unchanged, so an older clone keeps Windows line endings in its scripts (`env: 'bash\r'`); `/mi-doctor` checks for this.

- New `.gitattributes` (`* text=auto eol=lf`, binary lines for images and the `/mi-ingest` formats): a Windows clone checks every script out with LF. `/mi-init` adds the same file to the data root when it has none.
- One Python resolver: `common.sh` finds `python3`, `python` or `py -3` (3.8+, the Microsoft Store alias never qualifies), and every call goes through `mi_py` (scripts, hooks) or the new `scripts/py.sh` (command blocks), which add `-X utf8` and strip `\r` on Windows. macOS/Linux use `python3` with no probe.
- Every file the plugin writes is UTF-8 with LF; frontmatter readers accept CRLF.
- New `mi_path_norm` / `mi_path_eq`: saved and compared paths (the worktree fingerprint, auto mode's data-root exclusion, conventions-review paths and seed ids, the resolved plugin root) no longer differ between `/c/…`, `C:/…` and `C:\…`.
- Hooks: backslash file paths are validated; the batch-reviewer guard reads its input on stdin (new `hooks/guard_batch_reviewer.py`) and skips Python for every call that is not the batch reviewer's; both hooks are registered as `bash "${CLAUDE_PLUGIN_ROOT}/hooks/…"` with `"shell": "bash"`.
- Main-path fixes: Python gets paths as arguments (the structural validator fallback and `/mi-complete-workflow` Branch I), `scripts/uuid.sh` replaces `uuidgen`, `date -r` replaces `stat -f` (also wrong on Linux), and the blueprint-review ledger uses the system temp folder on Windows.
- Python starts the plugin's `.sh` files through `MI_BASH` (never WSL's `bash.exe`); `git hash-object` replaces `shasum` (the per-cwd plugin-root tempfile name changes once; old `summary-md-hash` cache entries miss once).
- Status line: `/mi-init-status-bar` writes `bash "<wrapper>"`, rewrites an existing bare-path entry without asking, finds the plugin by its exact marketplace key and carries the resolved Python in the wrapper. Existing wrappers keep working.
- Every `$CLAUDE_PLUGIN_ROOT` in `commands/` is quoted, so a profile folder with a space works; `tests/shell-portability` (below) checks the quoting.
- `/mi-doctor` and `/mi-init`: Windows install hints (winget, `{PY} -m pip`), a UAC notice, restart-and-rerun after installs, a stop with instructions when only PowerShell is available (Git Bash required, or WSL), a stale-CRLF check and a WSL `/mnt/<drive>/` warning. With no usable Python, `doctor.sh` still prints its JSON report (exit 2).
- Step 1a resolves the installed plugin with a `sed` lookup of the exact key `millwright-inspector-development-machine@millwright-inspector` — no Python before dependencies exist, and never an installed v2.
- Smaller items: `C:/…` data roots count as absolute; bundle test fixtures have shorter paths; a dead `/tmp` write in `mi_fm_set` is gone.
- First CI (`.github/workflows/tests.yml`): every `tests/*/run.sh` on `windows-latest` and `ubuntu-latest`; new `tests/smoke` end-to-end test.

**Command blocks run the same in zsh and bash** (from MIDM 2.0.1). Claude Code's Bash tool runs your own shell, which is zsh on a default Mac. A few command blocks only worked in bash. When one broke, Claude re-ran it inside `bash -c`, and Claude Code's removal check could stop that call for permission; in an unattended session it was denied. Every command and agent block now runs the same in bash 3.2, bash 5 and zsh.

- `/mi-update-blueprint`, `/mi-blueprint-review`, `/mi-blueprint-review-item` and `/mi-blueprint-review-consistency` parse their arguments with loops that work in both shells. A value flag given without a value now stops with `<flag> requires a value`.
- `/mi-blueprint-review` Phase F pipes the findings JSON to `blueprint-review.sh persist-findings <history> -` instead of writing it to a `/tmp` file with `echo`, whose zsh version turned `\n` escapes into raw line breaks. The Phase G `rm -f /tmp/mi-*.$$.*` line is gone; it could never match a file.
- `/mi-run` Step 2.5 tallies files and bytes per journal folder with `awk` (macOS bash 3.2 has no `declare -A`) and sums the total itself (`du -cb` fails on macOS).
- New `blueprints.sh clear-current` and `clear-implementation` own the folder deletes in `/mi-apply-impact --force`, `/mi-update-blueprint --force-regen`, `/mi-abort-workflow` and `/mi-draw-diagrams` (answer `n`). `clear-implementation` accepts only a fixed list of names and checks them all before removing anything.
- Every command carries a **Running blocks** note: run each block as written, with the Bash tool, never inside `bash -c`; a block that fails on shell syntax is reported as a plugin bug.
- New `tests/shell-portability/run.sh` lints every command and agent block (bash-only syntax, word-splitting reliance, recursive `rm`, shell wrappers, unquoted `$CLAUDE_PLUGIN_ROOT`, `bash -n` and `zsh -n`) and runs the rewritten blocks in bash and in zsh. It replaces `tests/fence-lint`.

## 1.12.0 — Conventions review after implementation

After implementation, the project's own rules and conventions are checked against the code that was written, and anything that breaks them lands in the review findings. Features already in flight when you upgrade run Step 6.5 at their next stage 3 → 5 transition.

- New `conventions-reviewer` agent: read-only (Read and Grep only), Sonnet at high effort. Set `MI_CONVENTIONS_REVIEW_MODEL` to use a different model (`sonnet`, `opus`, `haiku` or `fable`; anything else stops the run).
- New `/mi-conventions-review` command. It runs when stage 3 resumes, or by hand at stage 5 or 6. At most 3 reviewers run per wave.
- `/mi-continue` Resume Step 6.5 runs the conventions review before the stage-5 advance. If it fails, the workflow stops at stage 3. The stage-5 report gains a conventions-review line.
- Findings land in `inspector-review.md` with `source: conventions-review`. They are deduplicated by the seed id `conventions:<entry>:<file>:<sha8>[:r<N>]`, and marking one `wontfix` silences that sentence for that file.
- New `scripts/conventions-review.sh` (`prepare` and `ingest`) and `scripts/commits.sh changed-lines`, which lists the lines each commit range changed.
- The fixers (`review-iteration-runner` and `/mi-review` direct mode) follow a contradicting-findings rule: when two open findings ask for opposite things, they fix neither and flag both for the inspector.
- Rule `paths:` accepts a YAML list or a comma-separated string, with brace expansion.
- The self-ignoring `.gitignore` in `tmp/conventions-review/` and `tmp/bundles/` is now just `*`. The old `!.gitignore` line left `tmp/` showing as untracked in host repos that don't ignore it.
- New opt-in `tests/conventions-review/reviewer-checks.sh` runs the real reviewer through `claude -p` against four fixtures (violation, clean, decision suppression, not checkable). It is not part of `run.sh`.


## 1.11.0 — Skills across the workflow

**Breaking — finish or abort (`/mi-abort-workflow`) any active workflow before upgrading.** `config.md` entries written before 1.11.0 have no `stages:`/`skill:` fields, so `skills.sh brief` renders nothing for them, `/mi-update-blueprint` copies the old block as is, and ongoing workflows are not migrated.

- New `scripts/skills.sh` — the one reader of the skill selection: `inventory`, `lookup`, `brief`, `entries`, `suggestions`, `catalog-files`, `apply-installs`.
- Stage 1: `summary.md` gains `## Requested skills`; the journal digesters return a `## Named resources` section.
- Stage 2: `config.md`'s auto block is now `## Skills`, `## Load on demand`, `## Catalog suggestions`, with `stages:`/`skill:`/`path:` fields; `## Rules` is gone (rules load through Claude Code itself). The hand-off reports skills to install, suggestions to confirm, and things to set up yourself.
- Stage-2 approve gate: new Approve Step 1.5 resolves the feature branch (moved here from stage 3, which now only re-validates), installs the agreed catalog skills, and commits them as `chore(skills): install … from catalog` before `base-commit`.
- Stage 3+: the primer, the brainstorming chain (per-task `**Skills:**` / `**Review skills:**` lines), direct mode, the stage-6 runner, sidequests and the PR agents all receive the selected skills; `sidequest-reader`, `sidequest-writer`, `pr-review-fixer` and `review-comment-analyst` gain the `Skill` tool.
- `/mi-export-bundle` no longer emits "Implementation rules to follow".
- `/mi-doctor` reports the `catalog` CLI as optional. Bundle expansion needs a `catalog` with `list --json --bundles` (skills repo `b6b257c` or later).

## 1.10.0 — Claude as a fallback blueprint reviewer

Blueprint reviews no longer need codex. When codex is missing or unusable, the
inspector can run them on Claude instead.

- **Asked once per cycle.** `/mi-run` checks codex at Step 0.5. If it is unavailable,
  it asks: use Claude for this cycle's reviews, or install codex first. Choosing
  Claude saves `review-backend: claude` in `progress.md`.
- **Asked at review time too.** `/mi-blueprint-review` (and `-item`, `-consistency`)
  resolve the reviewer with `blueprint-review.sh resolve-agent`: a saved `claude`
  wins; otherwise codex if usable; otherwise ask — Claude or skip. Auto mode answers
  `claude`. This replaces stage 2's silent skip when codex was missing.
- **One wrapper, two backends.** `scripts/codex-review.sh` takes `--backend codex|claude`.
  The Claude backend runs `claude -p` in safe mode with only Read/Grep/Glob, resumes
  rounds 2+ with `--resume`, and keeps the `{threadId, content}` output and exit codes.
  Model: `$MI_REVIEW_CLAUDE_MODEL` (default `opus`). The reviewer sub-agents pass
  `--backend <agent>`; the batch-reviewer guard hook admits the flag.
- **Doctor.** When codex is missing or too old, `/mi-doctor` also checks the `claude`
  CLI (optional; a warning with an install hint if it is absent too). With a working
  codex it is not checked.
- **Doctor no longer hangs** on `plantuml-mcp-server --version`, which ignores the flag
  and serves on stdin; version lookups now run with stdin closed.
- **Visible in the report.** Phase G prints `Reviewer: <agent>`, and notes that a Claude
  review of a Claude-written blueprint is not an independent second opinion.

## 1.9.0 — Auto mode

One cycle-wide switch that lets the millwright answer most stage 1.5–8 prompts itself,
while the gates that need a human keep stopping.

- **Turning it on.** `/mi-run <folders> --auto` starts a cycle with auto mode on;
  `/mi-auto on|off` flips it mid-cycle, and `/mi-auto` with no argument prints the
  current state.
- **State.** `progress.sh get-top <field>` / `set-top <field>=<value>` read and write
  top-level `progress.md` fields (`auto-mode`, `completed-branches`) independently of
  the active feature; existing `get` / `set` are unchanged.
- **What it answers.** Each auto-answered prompt prints one
  `auto: <prompt> → <answer>` line and appends an `auto-answer` ledger row, then
  continues as if the inspector had replied. Covers the stage-1.5 queue-order
  confirmation, blueprint and implementation diagram prompts, branch creation on zero
  candidates, planning mode, execution mode, the blueprint-drift check, the manual-test
  plan/run offers and per-scenario auto-seeding, and the no-open-findings completion
  confirm.
- **What always stops.** Todo-item selection, D1 blueprint approval, the
  `mi-apply-impact` Step B.5 scope gate, the stage-3 launcher's never-auto-fire rule,
  the stage-2 review gate, the brainstorming design Q&A, two-or-more branch candidates,
  the stage-5 review stop, DTI Gate 1, and the three clear gates never auto-answer —
  auto mode prints a short line and waits, same as today, just shorter.
- **`/mi-implement`** ends the brainstorming design Q&A (typing it counts as design
  approval) and hands off to a shared `templates/auto-mode-chain-rules.md`: defer
  blocking questions instead of stopping, stay on the current branch, and — at chain
  end — walk any open points or deferred questions one at a time before finishing.
  Works whether auto mode is on or off.
- **Deferred questions.** `scripts/deferred-questions.sh` and
  `implementation/deferred-questions.md` record a question and the assumption taken
  instead of stopping the chain; answered entries marked `needs-finding` become
  `major` findings at Resume Step 6, while entries still left open are listed at the
  stage-5 review stop and block auto-completion (the no-findings path and the stage-6
  approve guard).
- **Stacked feature branches.** Zero-candidate branch creation now builds `feat/<slug>`
  (or `-2`, `-3`, …) straight from HEAD; at stage 8, a `stacked: <branch> is based on
  <previous> (unmerged)` note prints when the previous `completed-branches` entry is an
  ancestor and still unmerged — merge in queue order, or merge the last branch to take
  the whole stack. The `## GIT BRANCH` pre-fill from HEAD is now skipped for a
  `completed-branches` head, so the next feature gets its own branch instead of
  reusing the last one — this fix applies in every mode.
- **Stage-5 review stop.** Fires once per feature — at the manual-test hand-off, or at
  the Inspector Handler's entry when no test run reached it — and always halts with
  `auto: review stop for <feature> — check commits <base>..HEAD, diagrams and test
  results; add findings to inspector-review.md or leave it empty, then /mi-continue
  (No findings → it approves and completes.)`, listing any
  open deferred questions.
- **Guarded auto-approve.** `/mi-review` runs in `direct` mode under auto mode; the
  approve prompt only auto-answers when `auto.sh approve-guard` confirms every finding
  is `fix`/`re-implement` and `fixed` and no deferred question is still open — otherwise
  it prints which findings and questions need a human look and falls back to the normal prompt.
- **Clear-gate pauses.** The three `/clear` gates (`stage-2-to-3`, `stage-5-to-6`,
  `stage-8-to-2`) still stop and hand over in auto mode, just with a one-line
  `auto: clear gate <gate> — type /clear, then /mi-continue`.
- **Audit trail never drops silently.** When `ledger.sh` skips an append (exit 0 on
  its "still missing after init" path), `auto.sh` now prints
  `mi: warning: could not append ledger row …` instead of losing the row unseen.
- **Stacked note survives a resume.** A stage-8 run resumed through Branch I recovers
  the finished branch and base from the archived `primer.md` (or `review-context.md`),
  so the `stacked:` note still prints after an interruption.
- **Validation.** `implementation/deferred-questions.md` is now schema-checked by the
  validate-on-write hook, like every other workflow artifact.
- **One top-level writer.** `progress.sh set-top` and `finish --set` share
  `scripts/internal/progress_top.py`; `finish --set` therefore now refuses the
  protected fields `queue`, `completed`, `id` and `todo-list-id` as well as `active.*`.
- **Tests.** New `tests/auto-mode/run.sh` — behaviour, off-mode byte-for-byte
  fixtures, on-mode auto-paragraph placement, chain-rules single-sourcing, and a
  never-auto audit that greps `commands/` and `docs/` for manual-only language and
  diffs it against an expected list.

## 1.8.1 — Blueprint review Phase C runs without stalling

Two faults in the stage-2 auto-review, found on the first run after 1.8.0.

**The batch-reviewer guard blocked every call from a source checkout.** The
`hooks/guard-batch-reviewer.sh` hook loads from the *installed* plugin and only allowed
`<its own root>/scripts/codex-review.sh`. When the session runs inside the plugin's source
repo, the orchestrator resolves the plugin root to that checkout (§8.14 step 2), so
`resolve-reviewer` handed the batch reviewers the checkout's wrapper, and the hook
rejected every Phase C call with `is not this plugin's codex-review.sh`.

- The guard now also accepts `codex-review.sh` from any install of this plugin: an
  absolute path `<root>/scripts/codex-review.sh` whose `<root>/.claude-plugin/plugin.json`
  names `millwright-inspector-development-machine`. The command-shape rules are
  unchanged. The reviewer still cannot create files, so it cannot fabricate such a root.
  Relative paths are now rejected outright.
- Tests: a hook loaded from one install accepts another install's wrapper, and a
  wrapper under another plugin's root, under a root with no manifest, or on a relative
  path is still blocked. Restoring the 1.8.0 hook fails the first of these.

**The run stopped before spawning the Phase C batch reviewers.** `/mi-apply-impact` Step
B.5 runs `/mi-blueprint-review` inline, under `/mi-apply-impact`'s delegation contract.
That contract named only `lessons-filter`, `codebase-grounder` and `blueprint-diagrammer`,
and said "never spawn a sub-agent this command does not name". So the run built the
batch inputs, ended its turn with a status line, and spawned the reviewers only after
the inspector asked whether they were running.

- `/mi-apply-impact`'s contract now names `blueprint-batch-reviewer` and
  `blueprint-consistency-reviewer` (through Step B.5). `/mi-continue`'s names every
  sub-agent reached through the commands it auto-fires (`/mi-apply-impact`,
  `/mi-blueprint-review`, `/mi-review`).
- The "do not spawn" clause in all 11 contract notes now reads "…that neither this
  command nor an `mi-*` command it auto-fires names…".
- `/mi-blueprint-review`'s contract says auto-firing counts as invoking it. Phase C and
  Step B.5 say to build and dispatch each wave in the same turn. Phase E's prompt is the
  review's only pause for inspector input.
- §8.15 gains a "Nested commands" rule. A new lint check fails when a command with a
  contract auto-fires a `/mi-*` command (a `/mi-*` line in a fenced block) without
  naming that command's sub-agents.

## 1.8.0 — Blueprint review runs codex headless via `codex exec`

codex-cli **0.154.0** (2026-09-09, [openai/codex#42993](https://github.com/openai/codex/pull/42993))
removed the deprecated `codex mcp-server` entry point. The plugin registered that server
in `plugin.json`. On any current codex install it failed to connect (`CONNECTION_CLOSED`),
the `mcp__…codex__codex[-reply]` tools disappeared, and every `/mi-blueprint-review*` run,
including the stage-2 auto-fire, had no reviewer to call.

The reviewer now runs through the non-interactive CLI, behind a new wrapper that keeps the
contract the MCP tools had:

- **New `scripts/codex-review.sh`.** `open --effort R` starts a session
  (`codex exec --json`), and `reply --thread ID --effort R` continues it
  (`codex exec resume`). Both read the prompt on stdin and print
  `{"threadId", "content"}`, the same two fields the sub-agents already parsed. Every
  session is pinned to `sandbox_mode="read-only"` and `approval_policy="never"`. Exit `3`
  means the session was not found (codex's `no rollout found for thread id`), and the
  existing session-expiry fallback re-opens on it. `--effort` is passed on every `reply`
  because a resumed `exec` session does not lock settings the way `codex-reply` did.
  `check` verifies the CLI.
- **`plugin.json` no longer declares the `codex` MCP server.**
- **`blueprint-review.sh resolve-tool` → `resolve-reviewer`.** It prints the wrapper's
  absolute path after `check` passes. The orchestrator hands it to both reviewer
  sub-agents as the single spawn input `reviewer_cli`, replacing `reviewer_tool_name` /
  `reviewer_reply_tool_name`. The unprefixed-vs-plugin-prefixed tool-name resolution is
  gone because there are no tool names left to resolve.
- **`blueprint-batch-reviewer` keeps its read-only guarantee.** Its `tools:` is now
  `[Bash]` alone. A plugin agent cannot carry `hooks` frontmatter, and a
  `Bash(...)` specifier in `tools:` drops the whole tool. So the new plugin-level
  **PreToolUse hook `hooks/guard-batch-reviewer.sh`** identifies the agent by the hook
  input's `agent_type` and admits only
  `<plugin>/scripts/codex-review.sh open|reply … <<'DELIM'` (a quoted heredoc, with the
  delimiter as the last line). Anything else from that agent exits 2. Every other caller
  passes through untouched.
- **`blueprint-consistency-reviewer`** drops the four codex MCP tools and calls the same
  wrapper through its existing `Bash`.
- **`/mi-doctor`** checks `codex exec resume --help` instead of `codex mcp-server --help`.
  The codex-reply version note is removed.
- **Lint.** The batch-reviewer invariant now requires `tools: [Bash]` plus the registered
  guard hook. A new check fails on any live reference to the codex MCP tools or
  `codex mcp-server`.

No change to prompts, findings format, phases, or `review-history.md`.

## 1.7.1 — Feature-test entries are named after the cycle, not its first feature

`derive-feature-test-name` built the terminal entry's name from the **first ordinary
feature** in the queue — so a cycle covering `payments`, `audit-log`, `checkout` produced
`payments-feature-test`. That name said nothing about the cycle it belonged to, and it
moved whenever stage-1.5 reordering changed which feature sorted first.

The base is now the cycle's **journal folder(s)** — the semantic part of the quest slug,
which is what the folder holding `todo-list.md` is itself named after — kebab-normalized
and joined with `-`:

| Journal folders | Entry name |
| --- | --- |
| `whole-feature-test-workflow` | `whole-feature-test-workflow-feature-test` |
| `pricing-meeting`, `auth-rfc` | `pricing-meeting-auth-rfc-feature-test` |
| `Pricing Meeting`, `auth_RFC v2` | `pricing-meeting-auth-rfc-v2-feature-test` |

The quest **slug** is deliberately not used verbatim. It is
`YYYY-MM-DD-<kebab-joined-with-+>` plus an optional 3-hex collision suffix; its `+` join is
rejected by the `^[a-z0-9][a-z0-9-]*$` feature-name pattern that 13 schemas enforce, so a
multi-journal cycle would have produced a name failing validation in `todo-list.md`,
`summary.md`, and `progress.md`, and a `workflow-stream/` folder containing `+`. The date
prefix and collision suffix carry no meaning in a feature name either. Only the journal
folder names survive, sanitized.

- New `mi_quest_feature_test_base` in `scripts/internal/common.sh`, placed beside
  `mi_quest_compute_slug` so the two `kebab()` implementations stay visibly paired.
- A cycle whose `journal-folders` is empty or unusable now **fails loudly** at derivation
  instead of emitting a bare `-feature-test` that would fail schema validation later.
- The uniqueness gate is unchanged: ordinary feature names are still passed in, the
  candidate must still differ from every one of them and pass `feature-lineage-check`, and
  ordinal retry (`-2`, `-3`, …) still applies with its rename note on stderr.
- Because the base no longer depends on feature order, a stage-1.5 reorder can no longer
  change it — previously a live hazard, since re-deriving would rename a feature folder
  mid-cycle and strand its artifacts.

No migration: the name is read from the `feature-test:` frontmatter field by every
downstream consumer and never re-derived, so cycles already carrying an entry keep theirs.

## 1.7.0 — The whole-feature test: a terminal cycle entry that validates the seams

Testing each feature in isolation misses the places features meet. A multi-feature cycle
now ends with one extra queue entry that exercises the assembled work as a whole, and
scenarios that could not run during an individual feature can be deliberately carried
forward into it. Three features, 50 commits.

### A terminal feature-test entry in every multi-feature cycle

Stage 1 now emits one extra section — `<first-feature>-feature-test`, holding a single
item — whenever a cycle distils to more than one feature. The name is derived
deterministically and passes the same uniqueness gate ordinary names do. The entry is
auto-selected once no unselected ordinary item remains, and is **pinned last** in the
queue: stage-1.5 reordering cannot promote it ahead of ordinary work, and the pin's
rationale is recorded in `queue-rationale.md`.

A cycle distilling to exactly **one** feature emits nothing anywhere — no section, no
`## Feature:` digest, no queue entry, no folder. Single-feature cycles are byte-identical
to before.

### An abbreviated pipeline for that entry

The entry does not run the ordinary 8-stage workflow — there is nothing left to plan.
Stages 2 and 3 are skipped in a single atomic `advance-to 2 5`, landing directly on the
findings-and-manual-test machinery every feature already uses. No new `current-stage` or
`sub-flow` value was introduced; the fork lives entirely in dispatcher branches.

- **`<name>-feature-test/` has a narrower folder shape** — `implementation/` and `test/`,
  and deliberately **no `blueprints/`**. The four operations that assume a blueprint
  (`ensure-current`, `check-current`, `rotate`, `/mi-update-blueprint`) are documented as
  never called against it.
- **Diagrams frame the complete feature**, over the union commit range across every
  finished contributor rather than one feature's own work.
- **The whole-feature test plan is derived at run time** from the cycle's `IMPLEMENTED`
  items and the implementation itself. Items left `[ ] TODO` were never built and are out
  of scope, so a partially-selected cycle produces a plan covering only what shipped.
- **Findings reuse the existing loop verbatim** rather than forking it, and the entry is
  terminal: completing it closes the cycle.

### Deferred test items — carrying a scenario forward instead of losing it

A manual-test scenario that depends on a feature later in the queue previously had nowhere
to go: failing it was wrong, skipping it dropped the coverage silently. There is now a
fourth disposition.

- **`defer <reason>`** joins `pass` / `fail` / `skip` in the manual-test run, parking the
  scenario in a new `deferred-tests.md` artifact under the feature-test folder's `test/`
  child. Each entry carries its originating feature, scenario, action, expectations, and
  reason — enough to be run weeks later by someone who never opens the source workflow.
- **Offered only when a destination exists.** One predicate covers both cases that have
  none: a single-feature cycle, and the feature-test entry's own terminal run. When it
  refuses, every prompt string is exactly what shipped before. Autonomous runs never
  defer — deferral is inspector-driven by design.
- **A `DEFERRED` verdict** is recorded in the originating feature's own results via a new
  `deferred` counter, optional and defaulting to 0 so results files rendered before this
  release stay valid. Deferred scenarios remain inside `total`;
  `passed + failed + skipped + deferred == total` holds at every recompute site.
- **Merged into the whole-feature plan** at generation time, at a reserved anchor, each
  scenario keeping a `[deferred from <feature>]` marker so it stays traceable. The
  scenario-id grammar is unchanged.
- **Two completion gates** stop deferral from becoming a silent skip. The feature-test
  entry cannot finalize while a parked scenario has no verdict (`pass`, `fail`, and `skip`
  all resolve — the gate catches *absent* verdicts). Ordinary features get a report-only
  check that never blocks their own completion, because the entry that resolves those
  scenarios runs last.
- **The folder is created early**, at stage 1.5 when the entry is enqueued, so deferrals
  written during ordinary features have somewhere to land.

### Two shipped defects repaired along the way

Both were prerequisites of early folder creation, and both changed behaviour for cycles
that have nothing to do with deferral:

- `folder-id.sh ensure` was called with a bare feature name where a folder path is
  required, so the call died.
- `link-feature` was never called for a feature-test folder — its only other caller is
  forbidden against that shape. The folder therefore went unlinked, `feature-lineage-check`
  reported "no quest cycle references it", and `derive-feature-test-name` silently renamed
  the entry to `<name>-2` on the next cycle.

## 1.6.13 — Stage-4 first-run deadlock, and YAML auto-typing in frontmatter

Two reported bugs, plus a third of the same root cause found while verifying the fix.

### Stage 4 could never generate its first diagram set

`commits.sh diagrams-fresh` returns `missing` when there is no `.puml` set and no skip
marker — which is the state of *every* first-ever stage-4 run, since nothing creates
`implementation/diagrams/` before the generator does.
`mi-generate-implementation-diagrams` Step 1.5 read that as an invariant violation,
refused to generate, and told the inspector to run `/mi-draw-diagrams` — whose Step 2
dispatches straight back into the same body and re-hits the same branch. The documented
recovery was the loop. Step 1.5's own `stale` bullet meanwhile claimed it covered the
"diagrams don't exist yet" case, which the enum never produced.

- **Step 1.5's `missing` branch now generates** and prints *"no existing diagram set —
  generating from scratch"*. The `stale` bullet no longer claims the missing case.
- **The asymmetry is now the documented contract**, in `commits.sh` and at both call
  sites: `missing` means only "no set, no marker" — the *generator* reads it as nothing to
  reuse, while `mi-continue`'s Review-Resume Step 2.5 reads it, correctly, as an invariant
  violation, because there it means stage 4 claimed success and left nothing behind. The
  exit code is a routing hint, not a verdict.
- The Step 1.5 snippet gained `|| true`, since `missing` exits 1 by contract and that is
  now a normal path for this command.

### Unquoted timestamps crashed the frontmatter validator

YAML 1.1 auto-types an unquoted `2026-08-11T12:34:56Z` as a *datetime*, and
`validate-frontmatter.sh` serializes frontmatter to JSON for ajv — so a date-typed value
aborted validation with a raw `TypeError: Object of type datetime is not JSON
serializable` instead of producing a verdict, while every schema declaring such a field
declares it `type: string`.

- **The validator no longer crashes.** Date-likes are serialized back to ISO-8601 text so
  validation proceeds, with a one-line `warning:` naming each offending path so the
  unquoted write stays visible. Backstop for drift, not a substitute for quoting.
- **`manual-test-results.md.tmpl` was unrenderable**, which is what forced the frontmatter
  to be hand-written in the first place: its illustrative `<!-- -->` block contained
  `{{SCENARIO_ID}}` / `{{VERDICT}}` / `{{INSPECTOR_REPLY}}`, and the renderer fails loudly
  on any unsubstituted `{{TOKEN}}` anywhere in the file. Now `<ANGLE_BRACKETS>`, matching
  the sibling comment block. `frontmatter.sh init manual-test-results` works, and quotes
  the timestamp on its own.
- **`mi-manual-test-run` Step 1 now gives the exact `frontmatter.sh init` invocation**
  (including `TOTAL=!RAW!<n>` — `total` is an integer and the default encoding would quote
  it into a string) instead of leaving the render to be improvised. Step 4.1, which does
  legitimately rewrite the whole file by hand, now quotes `finished-at` and says why.

### Same root cause, found while verifying: `change-summary.md.tmpl`

The template hand-quoted `base-commit: "{{BASE_COMMIT}}"` and `head: "{{HEAD}}"`, but
`mi_render_template` already YAML-encodes frontmatter substitutions — so an all-numeric
SHA came out as the double-quoted `"'1234567'"` and failed its own `^[0-9a-f]{7,40}$`
pattern. This broke the all-numeric-SHA regression check documented in `commits.sh`'s own
contract block, which fails on 1.6.12 and passes now. Quotes removed.

**New project-doc §8.4 "Template authoring rules"** records all three lessons: never
hand-quote a frontmatter placeholder, use `!RAW!` for integer fields, and never put a
`{{PLACEHOLDER}}` in an illustrative body comment.

## 1.6.12 — Delegation is part of the command contract

Field report: a stage-2 run stopped mid-flight and asked the inspector to adjudicate a
rule collision. `/mi-apply-impact` structurally requires three sub-agents
(`codebase-grounder`, `blueprint-diagrammer`, `lessons-filter`), and §8.13's main-read
budget *forbids* main from doing that work itself — while Claude Code ships a default
instruction not to call the Agent tool unless the user requested it. Refusing to delegate
left only two outs: blow the budget, or ship an ungrounded blueprint.

**Root cause — the plugin never granted its own permission.** Eleven commands (16 call
sites) name sub-agents they cannot run without, but no command said that invoking it
*constitutes* requesting them. The collision was structural and would recur at nearly
every stage, since 11 of the 24 commands delegate.

### What changed

- **New project-doc §8.15 — "Delegation is part of the command contract".** Invoking an
  `mi-*` command *is* the user requesting the delegations that command declares: the
  sub-agents are named in the command body, their contracts live in `agents/`, and the
  command cannot satisfy its own spec without them. A default aimed at *unrequested*
  fan-out does not reach a delegation the user requested by name when they typed the
  command. The boundary is stated exactly so the default keeps its teeth — sanctioned
  means a sub-agent this command names, at the step that names it, for the work described
  there; everything else (unnamed sub-agents, invented parallelism) stays forbidden.
- **Self-sufficient "Delegation contract" note in all 11 delegating commands**, under the
  H1 next to the Runtime-bootstrap note, each naming its own sub-agents and the step that
  spawns them — so an agent can act on it without reading §8.15. `mi-continue` additionally
  records that handlers auto-firing another `mi-*` command inherit that command's contract.
- **No silent downgrade.** Every note states that a delegation which genuinely cannot run
  (type unavailable, harness refusal) must be reported and stop the command — never
  quietly performed in main. §8.13 now cross-references §8.15 for the same reason: the
  budget forbidding main from the work is what makes the delegation mandatory.
- **Lint guard (3 new checks).** Every command on the delegating list carries the note and
  cites §8.15; a reverse drift net fails when a command names a `subagent_type` but is
  absent from that list (a new delegation site that never got the note); and §8.15 must
  exist in the project doc. Negative-tested: removing one note fails the suite.

## 1.6.11 — Readable requirements: inline reference glosses + one-sentence walkthrough summaries

Both changes target the same reader: the inspector approving `requirements.md` at the
stage-2 gate. The file was written at the right altitude but still assumed the reader
already knew what `AUTH-003`, `services/payments/`, or `JWT` meant, and the optional
walkthrough opened each item with a paragraph rather than a takeaway.

### What changed

- **Inline glosses on every reference (non-normative, ≤ 3 words).** New rule in
  `docs/blueprint-regeneration.md` Step A: whenever an item names another item id, a
  file/folder/module path, a symbol, a link, or an abbreviation, a parenthetical gloss of
  at most 3 words follows it on first mention **inside that item** — `AUTH-003 (JWT role
  claims)`, `services/payments/ (payment handlers)`, `JWT (signed login token)`. It
  applies to the top-level bullet and every nested sub-bullet (`**Shipped-code impact:**`
  included). Repeat across items (each is read on its own), never within one. Skipped when
  the sentence already explains the reference and for universally-known terms (HTTP, URL,
  JSON, ID, API, CLI, UI, DB). The reference itself always stays verbatim — the gloss goes
  beside it, never instead of it, so ids and paths remain greppable. Mirrored in
  `templates/requirements.md.tmpl` and in `/mi-update-blueprint` Step 4b, where the
  rewritten Goals items gloss the real post-implementation symbols read out of the diff.
- **Both reviewer prompts treat glosses as invisible.** `blueprint-reviewer-prompt-batch`
  and `-consistency` now put glosses out of scope alongside the `_In plain terms:_`
  sub-bullet: never flagged as vague or as introducing a component, never a source of a
  requirement, and — for the consistency pass — two differently-worded glosses on the same
  reference are not terminology drift. Without this the ≤ 3-word aid would have read as an
  under-specified requirement and the review would have grown the file fixing it.
- **A one-sentence summary opens every walkthrough item.** `/mi-apply-impact` Step 3.3 now
  presents three bars per item instead of two — a single plain sentence, then the 2–4
  sentence explanation, then the worked example — each a level more concrete than the last.
  The new bar carries no item ids, paths, symbols, or acronyms and leads with the outcome
  rather than the mechanism; it is never skipped for "simple" items and never collapsed
  into the paragraph below it. The stage-2 hand-off message advertises it.

## 1.6.10 — Scope-expansion gate: blueprint review stops growing `requirements.md`

Field report: blueprint reviews kept adding new mechanisms to the requirements without
asking, so the file got bigger on every run.

**Root cause — the fix step had no scope contract.** Both reviewer sub-agents documented
exactly how to manipulate `<!-- REVIEW-FINDING -->` comment blocks, and both round-2+
prompts opened with "I applied your suggested fixes", but nothing defined what *applying a
fix* was allowed to change. Three things compounded it: `--auto-iter 5` gives up to five
fix rounds per batch and per consistency pass; the reviewer's in-scope list ("missing
acceptance criteria", "ambiguous edge cases") makes *adding* the cheapest way to resolve
anything; and `review-history.md` had no "the human decided against this" state, so a
mechanism the inspector implicitly rejected was rediscovered and re-applied on the next
run.

### What changed

- **`scope_impact` on every finding** — `clarifying` (restates existing intent: wording, an
  already-implied AC, the seam the item already points at, picking one of two readings the
  text contains) or `expanding` (requires building something the spec lacks today: retry,
  caching, audit trail, versioning, rate limiting, migration, feature flag, background job,
  new endpoint, new config surface, new error regime, a new AC implying new work, a new
  item, an untouched seam). Independent of severity. Both prompt templates now instruct:
  prefer the smallest fix, prefer deleting ambiguity over adding mechanism — and an
  `expanding` finding is *legitimate*, it just isn't the reviewer's decision to apply.
- **The fixer applies `clarifying` fixes only.** `expanding` fixes are never auto-applied.
  Both sub-agents verify the reviewer's self-label (a "clarifying" fix introducing a noun
  the spec lacks — component, policy, store, job, flag, endpoint, lifecycle — is
  reclassified and skipped), treat missing/unknown values as `expanding`, and bound even
  clarifying fixes to the smallest span (a net addition beyond ~2 lines is itself the
  signal that mechanism is being added).
- **New Phase E — scope-expansion gate.** All expanding findings are shown once, as one
  compact list, each a single line naming the mechanism it would add, alongside the run's
  growth stat. The inspector answers `none` (default), `all`, an id list, or `keep <ids>`.
  Only approved fixes are applied. Non-interactive runs apply nothing and record
  `still-present` — silence is neither consent nor refusal. Ledger-enforced exactly like
  Phase C: `skipped` is sanctioned only when marked `--findings 0`, so the gate cannot be
  quietly bypassed. Both wrapper commands run it too (Mode B of `-item` excepted: stateless,
  applies nothing).
- **Declined proposals are remembered.** Phase F persists them as `last-status: deferred`
  with a `deferred-reason`, and `build-summary` renders them into every future reviewer
  session under "DECLINED BY THE INSPECTOR — do NOT re-raise". Without this the gate would
  hold for exactly one run. `deferred` is terminal (doesn't inflate
  `finding-count-unresolved`); the summary protects declined entries ahead of legacy lows,
  keeps at least the 5 most recent, and says when older ones were dropped for budget.
- **Deferred findings no longer burn iterations.** An item or file whose only remaining
  findings are `expanding` is converged — the fixer cannot act on them by contract. The
  consistency reviewer gains a `stable-deferred` exit; delta prompts name the deferred ids
  and forbid re-raising them, escalating them, or proposing the same mechanism under
  another name.
- **Growth is now reported.** New `blueprint-review.sh size-stat` (body lines / items /
  bytes, with frontmatter and finding blocks excluded) is captured as a Phase A baseline
  via a new `ledger … meta` key/value store and reported in Phase G, so creeping expansion
  is visible run over run even when each individual fix looked reasonable.

### Tests

Seven new cases in `tests/blueprint-review/run.sh`: declined findings render as
do-NOT-re-raise and not as unresolved; `deferred` is terminal in the counters; `scope-impact`
is persisted on new findings; `size-stat` strips frontmatter and finding blocks; Phase E
cannot be skipped while expanding findings exist; `ledger meta` round-trips across
invocations; and a wiring guard across templates, agents, and the orchestrator. 59 pass,
0 fail.

## 1.6.8 — Blueprint-review severities, shipped-code regression checks, guided manual tests

Three changes, one theme: make the quality gates say what actually matters and let the
inspector see it for themselves.

### Blueprint-review severities: `blocker | critical | high | medium` (no `low`)

- **Two new severities.** `blocker` — the item cannot be implemented as written, or
  implementing it breaks already-shipped behavior with no stated migration; work stops
  until a human resolves it. `critical` — implementations will diverge AND the wrong
  branch costs data, security, or a silent regression. `high` and `medium` keep their
  existing meanings.
- **`low` is out of scope, not just deprioritized.** Both reviewer prompt templates
  declare the class unreportable, and both reviewer sub-agents apply a deterministic
  severity gate that **drops** any `low` the reviewer emits anyway — no block appended,
  no `F-NNN` allocated, never re-mapped up to `medium`, reported as `dropped-low: N`. A
  round whose `new[]` was entirely dropped counts as empty for every convergence check,
  so nits can no longer keep a loop iterating.
- **Backward compatible.** `severity: low` blocks written by earlier versions stay in
  place, still parse, and still reconcile. `build-summary`'s rank table keeps `low` last
  (`blocker < critical < high < medium < low`) so legacy histories truncate
  deterministically, and legacy `low` is now the *only* severity the truncation loop may
  drop — an over-budget summary of reportable findings accepts the overrun instead.
- Reporting updated end to end: the consistency reviewer's `stable-medium` exit no longer
  fires while a blocker or critical is kept, count lines read `<B>B/<C>C/<H>H/<M>M`, and
  Phase G escalates each remaining blocker/critical on its own line.

### Requirements are written and reviewed against already-shipped code

- **Grounding pass (stage 2).** `codebase-grounder` now assesses regression risk as a
  first-class deliverable: a per-item `**Shipped-code impact:**` line (which call sites,
  consumers, routes, events, tables, or UI flows depend on the seam today; what changes
  for them; what must keep holding and how to observe it) plus a cross-item
  `## Shipped-code regression risks` section in `grounding-report.md`. Symbol and
  call-site searches are explicitly free against the ≤ 5-file-per-item budget.
- **Requirements body.** Every `## Goals` item carries a **normative** nested
  `- **Shipped-code impact:** …` bullet. `none — additive only` is a valid answer;
  omission is not, and an item the grounding pass never assessed is written `unassessed`
  and surfaced in the hand-off rather than guessed at. `/mi-update-blueprint` re-derives
  the same bullet from the `base-commit..HEAD` diff.
- **Review.** Shipped-code regression is an in-scope finding class for both passes — per
  item in the batch template, file-wide (two items that jointly break a contract, a
  Non-goal contradicted by a Goal) in the consistency template. Reviewers ground findings
  in the item's own bullet, the grounding report, and bounded read-only repo access
  (~5 files, only when a concrete path or symbol is named).
- **Manual testing.** The plan's regression-seam coverage cell now starts from those
  bullets: every named consumer that "must keep holding" is a required scenario.

### Manual testing: guided mode + post-autonomous re-run

- **New `guided` env-mode — what `y` now selects.** The millwright brings the whole local
  environment up itself (the same bring-up machinery as autonomous), then walks the
  inspector through the plan one scenario at a time: what it checks in ≤ 2 plain
  sentences, one concrete example, exactly what to do — then waits for the inspector's
  `pass` / `fail` / `skip` / `pause`. Verdicts stay the inspector's; the millwright never
  self-determines one, and never presents two scenarios in a turn.
- **Mid-walk additions.** The inspector can ask for anything to be recorded as they go:
  notes fold into that scenario's `Observation:`; ad-hoc extra checks land as
  `### INS-<n>` blocks under a new `## Inspector-added checks` section that is excluded
  from the plan-shaped counters, the cursor, and seeding. Verdict-block parsing is now
  explicitly scoped to `## Per-scenario verdicts` so the two never mix.
- **`interactive` is unchanged and still reachable** via `/mi-manual-test-run
  --interactive-env` (and remains the compatibility reading of a *missing*
  `manual-test-env-mode`); `y` simply no longer selects it, because "run the app for me,
  then walk me through it" is the common case. Two follow-ons so nothing defaults
  silently: a forced plan regeneration resets the mode to `guided` (matching what `y`
  selects) rather than `interactive`, and a bare `/mi-manual-test-run` on a fresh run
  with no persisted mode and no flag **asks** which mode to use instead of assuming —
  never on a resume, and never on an auto-fire path, both of which always have an
  explicit value.
- **Guided re-run after a hands-off run.** An autonomous run now always offers a guided
  walkthrough when it finishes — a machine's verdicts are not the same as the inspector's
  eyes. `/mi-manual-test-run --rerun-guided` (Branch D) is the same path, directly
  invocable later: it rotates the finished results into history, keeps the plan (so the
  `seed-family-id` and therefore idempotent re-seeding survive), resets the markers to a
  running guided run, and converges into the normal Branch A flow. It never closes or
  reopens IRs — a scenario the millwright failed and the inspector passes stays seeded
  until the inspector resolves it.

### Tests

`tests/blueprint-review/run.sh` gains three cases: blocker > critical > high > medium
ordering in `build-summary`, no reportable severity dropped from an over-budget summary,
and a wiring guard that the templates/agents declare the new vocabulary and carry no stale
`high|medium|low` enum. 52 pass, 0 fail.

## 1.6.6 — Canonical `$CLAUDE_PLUGIN_ROOT` resolver documentation (§8.14)

Claude Code does not inject `$CLAUDE_PLUGIN_ROOT` into Bash tool subshells
(anthropics/claude-code#48230), so on marketplace installs every command's
`$CLAUDE_PLUGIN_ROOT/scripts/…` reference silently depended on the executing agent
improvising a resolution. Only `mi-continue.md` documented the resolver; the other 23
commands assumed the variable worked.

### What changed

- **New project-doc §8.14 — "Resolving `$CLAUDE_PLUGIN_ROOT` in Bash blocks".** The
  canonical writeup: why the env var is best-effort, why the resolver must be an
  inline pattern (finding a script requires the very root being resolved), the
  three-source fallback (validated env var → source-repo `$PWD` → `installPath` from
  `~/.claude/plugins/installed_plugins.json`), refuse-with-environmental-diagnostic,
  and the export + per-cwd-tempfile persistence with the per-block recovery one-liner
  (each Bash call is a fresh subshell — anthropics/claude-code#2508).
- **`mi-continue.md` Step 1a** named as the reference implementation; its inline
  resolver is unchanged and its rationale now cites §8.14.
- **Standard "Runtime bootstrap" note added to the other 23 commands** that use
  `$CLAUDE_PLUGIN_ROOT`, directly under each H1. The note is self-sufficient (inlines
  the three-source order and persist/recover steps) so an agent can act on it before
  it can read the doc.

## 1.6.5 — Blueprint-review fixes: reference manifest bugs + codex tool-name portability

Two field-reported defects, both verified against the repo before fixing.

### What changed

- **`/mi-apply-impact` Step B.4.5 — two bugs, the second masked by the first.**
  (1) The manifest builder called `quest.sh slug` with no args — which
  unconditionally errors (it computes slugs from journal-folder args; the active-slug
  accessor is `quest.sh current`) — and the `|| true` swallow left `active_slug`
  empty, silently dropping `summary.md` from every review manifest's reference list.
  (2) The summary reference path was one directory level too shallow
  (`../../../quest/…` resolves to `workflow-stream/quest/…`; references resolve
  relative to the manifest's directory, so four levels are needed). Both fixed;
  codex reviews now receive the full reference set.
- **Codex MCP tool-name portability.** The reviewer agents' `tools:` frontmatter
  pinned unprefixed `mcp__codex__codex[-reply]`, which only resolves when the codex
  server is registered at user/project level; marketplace installs register it via
  `plugin.json` and expose plugin-prefixed names
  (`mcp__plugin_millwright-inspector-development-machine_codex__codex[-reply]`),
  leaving the agents with no resolvable tools. Fixes: both spellings listed in the
  agents' `tools:` (unresolvable names drop out of the allowlist); agent bodies now
  call the `reviewer_tool_name` / `reviewer_reply_tool_name` spawn inputs instead of
  hard-coded names; `/mi-blueprint-review` Step 1 gains an explicit tool-name
  resolution step (verify inventory → reassign to prefixed spellings → refuse with a
  `/mi-doctor` pointer if neither exists) whose resolved values feed every direct
  call and spawn input; the two wrapper commands reference the same rule.

## 1.6.4 — Feature-name uniqueness gate (workflow-stream collision prevention)

Fixes artifact mixing when two different journal folders distill to the same feature
name: journal `general-fixes-1` (completed workflow) and `general-fixes-2` (new cycle)
both produced feature `general-fixes`, so the new cycle's artifacts landed in the
completed workflow's `workflow-stream/general-fixes/` folder.

### What changed

- **New `folder-id.sh feature-lineage-check <feature>`** — answers "may the active
  cycle safely use this feature name?" from the existing folder-linking metadata
  (quest `reference.md` journal-refs/feature-refs). Exit 0 = safe (folder absent,
  already linked to the active cycle, or shares a source journal folder — genuine
  continuation); exit 3 = collision (lineage disjoint); exit 4 = unknown lineage
  (pre-linking folder / orphan — treated as collision).
- **`/mi-run` Step 3 — mandatory uniqueness gate** before `todo-list.md` is written.
  Colliding candidates are renamed automatically, preferring the source journal
  folder's own name (journal `general-fixes-2` → feature `general-fixes-2`); the
  final names flow into `related-features`, `summary.md`, and the queue together, and
  renames are surfaced in the Step 6 hand-off. Intentional cross-cycle reuse (test
  plans, `decisions.md`) still works: re-selecting the feature's original journal
  folder passes the check as same-lineage.
- **`/mi-apply-impact` activation backstop** — the same check runs at fresh
  activation (before `ensure-current` creates/links the folder) for cycles
  scaffolded before the gate and hand-edited queues; on collision it halts with the
  lineage diagnostic and asks the inspector to `proceed` (knowing reuse) or abort
  and fix the name at stage 1.

## 1.6.3 — Optional requirements walkthrough at the stage-2 review gate

The stage-2 hand-off (blueprints + diagrams generated, inspector asked to review)
now offers a guided, one-item-at-a-time walkthrough of `requirements.md` — replacing
the custom prompt inspectors used to paste by hand.

### What changed

- **`/mi-apply-impact` Step 3.2** — the hand-off message offers `walkthrough`
  (natural-language equivalents accepted) alongside `/mi-continue`. The same offer
  appears on the `check-current=0` re-entry short-circuit, which is the same review
  gate re-entered.
- **New Step 3.3 — the walkthrough loop.** Enumerates the top-level items under
  `## Goals (this cycle)` / `## Planned (future cycles)` / `## Non-goals (out of
  scope)` in file order and presents exactly one per turn: item quoted verbatim, a
  2–4 sentence jargon-free explanation, and one concrete input → observable-outcome
  example — required to go deeper than the item's inline `_In plain terms:_` /
  `_Example:_` sub-bullets, never repeat them. Waits for `next` between items;
  questions keep the cursor on the current item; `stop` exits early with a
  remaining-items note.
- **Decision capture** — mid-walkthrough scope decisions are persisted immediately
  (a `requirements.md` edit or a `decisions.md` entry) instead of relying on the
  Approve Handler's end-of-stage sweep, whose recent-turns window a long walkthrough
  can outrun.
- **No state mutation** — purely conversational (one context-ledger row), repeatable,
  and not a substitute for the explicit `/mi-continue` approval gate. Project doc
  stage-2 section updated to match.

## 1.6.2 — Manual-test depth: exhaustive plans + no-skip autonomous runs

Two quality tightenings on the stage-5 manual-test sub-flow.

### What changed

- **`/mi-manual-test-plan` Step 5 — mandatory scenario depth & coverage bar.** The
  plan is now generated against an explicit coverage matrix: every Goal (happy +
  failure path), every changed area, edge/boundary cases, error paths with the
  specific error surface, state transitions & idempotency, regression seams, and
  non-goal boundaries — each cell needs ≥1 scenario or an explicit waiver in the
  new `## 4. Coverage notes` section (template gains the section + `{{COVERAGE_NOTES}}`,
  kept outside § 3 so scenario parsers never mistake a waiver for a scenario).
  Per-scenario depth bar: executable without reading the source, copy-paste-concrete
  Actions, one observable per Expected bullet. Scenarios must also be written
  autonomous-runnable — each Expected names WHERE it is observable, and visual-only
  checks list machine-checkable side-effects.
- **`/mi-manual-test-run` autonomous mode — 100%-execution contract.** New 3.2b
  item 4: attempt every scenario with real tools before judging; pre-judging from
  scenario text, similarity, or effort is banned. The `skip` verdict (3.3b) is now
  a last resort gated on a three-step attempt protocol (run the Actions, try every
  observation channel per Expected, seek an objective proxy for subjective checks),
  with an explicit list of invalid reasons ("similar to previous", "low value",
  time/effort, "likely passes"). New pre-finalize skip audit in Step 4.1: before
  `state: complete`, every skip verdict is re-checked against the bar — convenience
  skips re-enter the Step 3 loop and get executed; the autonomous roll-up now lists
  each surviving skip with the unobservable expectation and channels attempted.

## 1.6.1 — Ship the `stage-5-to-6` clear-point gate

Implements the third clear-point the docs already described: `/mi-review` now offers
the inspector a `/clear` between stage-5 findings authoring and the stage-6 review
session. Stage 6 was always designed to rehydrate from disk (`review-context.md` is
composed fresh from canonical files; brainstorming iterations run in fresh sub-agents),
so the gate flushes the bulkiest main-context stretch of the workflow — the
manual-test-run transcript and findings back-and-forth — at zero information cost.

### What changed

- **New Step 1.5 in `/mi-review`** — mirrors the `stage-2-to-3` gate in
  `/mi-continue`: a mandatory `decisions.md` write-check (Step 1.5a sweeps
  uncaptured stage-5 verbal decisions into `## Stage 5 — Findings canonicalization`),
  then a one-shot branch on `progress.sh has-clear-recommendation stage-5-to-6`
  (Step 1.5b): first entry records the flag, appends a `clear-offer-recommendation`
  ledger row, prints the recommendation, and halts before `sub-flow`/stage mutate;
  re-entry appends `post-offer-resume` + rehydration ledger rows and proceeds.
  Stage-6 re-launches (review-loop rotations) and pre-gate mid-flight features
  skip the gate silently (`gate_state=not-armed`).
- **Inspector Step 3b in `/mi-continue`** — no longer prints "review session is now
  live" when `/mi-review` halted at the gate; the gate's recommendation is the
  terminal message and the next `/mi-continue` re-enters the handler idempotently.
- **Docs aligned** — project doc §5 stage-6 launcher + §8 `/mi-review` entry now
  describe the shipped gate; the Step 2.5 fold-in note in `mi-review.md` no longer
  hedges on the gate being unshipped. No schema or script changes:
  `clear-recommendations` already enumerated `stage-5-to-6`, and
  `add-/has-clear-recommendation` were already id-agnostic.

## 1.6.0 — Workflow-completion lessons distillation (stage 8)

Closes the lessons loop: until now `lessons-learned.md` had exactly one writer — the
`pr-review-fixer` sub-agent on the standalone GitHub-PR-review path — so a workflow that
never went through an external PR review produced zero lessons, even though the
consumption side (stage-2 `lessons-filter` injection into blueprint creation) was fully
built.

### What changed

- **New `agents/lessons-distiller.md`** (sonnet / high; `Read`, `Bash`, `Grep`).
  Reads the finished cycle's evidence artifacts — `inspector-review.md` (resolved
  IR-NNN blocks, especially `re-spec` / `re-plan` tier), `review-history.md`,
  `manual-test-results.md`, `decisions.md`, `change-summary.md`,
  `grounding-report.md` — and appends at most **5 generalizable lessons** per cycle
  via `lessons.sh append`. Judgment bar: "would knowing this at stage 2/3 have
  changed an artifact or the approach?" Zero lessons is a valid outcome; existing
  `L-NNN` entries are read first to avoid duplicates (the stage-2 filter is
  haiku-class — noise degrades its selection).
- **New Step 3.5 in `/mi-complete-workflow`** — runs on Branch III only, *before*
  Step 4's rotation so evidence artifacts are still at their live paths. Stage 8 is
  the universal funnel (both the findings path 6→7→8 and the no-findings
  auto-finalize path 5→7→8 end there), so every completed workflow now distills.
- **Idempotency fence.** Every distilled lesson's `--source` begins with
  `workflow:<feature>/<requirements-id>`; Step 3.5 greps for that prefix before
  spawning, so crash-and-reenter (and the 0a/I/II recovery branches) never
  double-append. `lessons.sh append` continues to self-validate after each write.
- **Best-effort contract.** A `blocked` / failed distillation logs a warning and
  completion proceeds — Step 3.5 can never wedge stage 8.
- **Docs widened** (`lessons.sh` header, project doc §3.1/§5/§6.2/§7.3/§8.5/§8.6/
  §8.13/glossary, sub-agent return-contract binding table): `lessons-learned.md` is
  now "PR-review **+ workflow-completion** lessons" with two writers.

## 1.5.0 — Blueprint review token-reduction refit

**Breaking CLI change.** Replaces v1.2.x's positional `<max-c-iter> <max-i-iter>` args
with a single `--auto-iter N` flag (default `3`). Per-batch concurrency exposed via
`--concurrency N` (default `3`). Default `--batch-size` reduced from `5` to `3`.

Net effect on a 20-item stage-2 auto-fire (REPORT-4 baseline → v1.5 projection):
codex calls drop ~107 → ~25; token cost drops ~1M → ~50k; wall-clock drops ~60–80 min
→ ~10–15 min. Finding quality preserved (REPORT-4 evidence that iter-1 per-item review
self-regulates at ~4 findings regardless of iteration budget).

### What changed

- **`mcp__codex__codex-reply` session continuation** for all rounds ≥ 2 within a single
  review loop. Round 1 opens the session via `mcp__codex__codex`; rounds 2+ ship
  delta-only prompts (the file / batch content lives in session state). When
  `codex-reply` is unavailable (codex-cli < 0.130.0), sub-agents fall back to stateless
  mode (~60% reduction instead of ~95%).
- **Per-batch reviewer** (`agents/blueprint-batch-reviewer.md`) replaces the per-item
  reviewer. One sub-agent per batch of 1..N items; one codex session per batch.
  Standalone `/mi-blueprint-review-item` becomes a thin `batch_size=1` wrapper.
- **Consolidated phase structure.** v1.2.x's initial consistency fix-loop is gone;
  Phase D becomes the single fix-and-converge consistency pass that sees Phase C's
  per-item findings as inline context. Phases run: A (preflight + summary build) → B
  (enumerate) → C (per-batch parallel waves) → D (consistency) → F (persist) → G
  (report).
- **`review-history.md` sibling artifact** for cross-cycle memory. Co-located with
  `requirements.md` in `blueprints/current/`; rotates with the blueprint at
  `/mi-update-blueprint` and `/mi-complete-workflow` (via the wildcard
  `blueprints.sh rotate` move — no special-case wiring). Append-only within a
  blueprint version. Main builds a deterministic ≤ 1500-token summary
  (`scripts/blueprint-review.sh build-summary`) for every reviewer session opener so
  the reviewer avoids re-discovering resolved findings.
- **Envelope trim** (~30–50% per-call prompt-size reduction):
  - YAML frontmatter stripped from `{{FILE_CONTENT}}`.
  - `{{EXISTING_FINDINGS}}` bullet list collapsed to a one-line pointer (single
    source of truth: inline `<!-- REVIEW-FINDING -->` blocks).
  - `{{LESSONS_BLOCK}}` removed from per-item / batch review (cross-item by nature —
    Phase D's consistency pass catches lesson-violating findings).
  - Reconciliation contract prose compressed (~110 lines → ~50).
- **New `scripts/blueprint-review.sh` subcommands:** `build-summary` (deterministic
  history-summary renderer with truncation invariant that protects unresolved-high
  and current-item-tied resolved findings), `persist-findings` (append new + update
  existing-to-resolved/dropped + recompute frontmatter counters).
- **New schema + template + hook validation** for `review-history.md`.
- **`mi-apply-impact` Step B.4** lazily inits `review-history.md` before Step B.5's
  orchestrator auto-fire. Step B.5's CLI invocation collapses to the new shape;
  defaults cover the rest. `--force` cleanup explicitly removes `review-history.md`.
- **`mi-update-blueprint` and `mi-complete-workflow`** carry `review-history.md`
  through rotation / archive alongside `requirements.md` (no code change — the
  wildcard `blueprints.sh rotate` covers it; only descriptive prose updated).
- **`mi-doctor` annotates the codex check** with codex-reply availability based on
  installed codex-cli version (>= 0.130.0 gets the v1.5 cost-reduction path).

### Removed

- `agents/blueprint-item-reviewer.md` (replaced by `blueprint-batch-reviewer.md`)
- `templates/blueprint-reviewer-prompt-item.md.tmpl` (replaced by
  `blueprint-reviewer-prompt-batch.md.tmpl`)

### Testing

17-case integration harness at `tests/blueprint-review/run.sh` covers schema
validation, init template, hook validation (positive + outside-data-root no-op),
`build-summary` (filter / truncation / scope), and `persist-findings` (append / status
update / counter recomputation). Seven manual scenarios in
`docs/superpowers/plans/2026-05-23-blueprint-review-token-reduction-manual-tests.md`
cover the live-codex paths (cold start, warm history, 20-item stress, single-item,
mid-run abort, codex-unavailable, session-expiry fallback).

### Migration

- Breaking CLI change. No back-compat shim. Existing scripts invoking
  `/mi-blueprint-review` must drop the two positional iter args.
- Existing blueprints get a `review-history.md` lazily initialized on the first v1.5
  run. No backfill of historical findings — they were never preserved before.
- Reviewer prompt rendering changes shape; the multi-item `items[]` array in batch
  reviewer responses is the new contract for any external consumer.

See [`docs/blueprint-review-token-reduction/plan.md`](./docs/blueprint-review-token-reduction/plan.md) for
the full design and [`docs/blueprint-review-token-reduction/phase-0-findings.md`](./docs/blueprint-review-token-reduction/phase-0-findings.md)
for the verified `mcp__codex__codex-reply` MCP shape. The v1.2.x prior art
([`docs/blueprints-review/plan.md`](./docs/blueprints-review/plan.md)) carries forward
unchanged: item enumeration, canonical region descriptor, `alloc-final-id` semantics.

## 1.3.0 — Blueprint-lessons injection at stage 2

Stage 2 now consumes prior PR-review lessons. A new `lessons-filter` sub-agent
spawned from `mi-apply-impact`'s Pre-Step A reads `lessons-learned.md`,
picks blueprint-creation-relevant entries for the active feature, and writes
`workflow-stream/<feature>/implementation/blueprint-lessons.md`. That artifact
is then read by main (composing `requirements.md`), the `codebase-grounder`
sub-agent, and the codex blueprint review (consistency + per-item phases via
sibling-detection in the orchestrator and its two single-purpose variants).
At stage 8 the artifact rotates into `history/v[N+1]/implementation/`
alongside `grounding-report.md`.

Before this release, `lessons-learned.md` was only consumed at stage 3 (via
`config.md`'s `## Lessons learned` pointer). Blueprint-level mistakes the
inspector had already caught in prior cycles could recur in fresh blueprints,
and the codex blueprint review couldn't flag them either.

### What changed

- **New `lessons-filter` sub-agent** (`agents/lessons-filter.md`,
  `haiku/medium`): reads `lessons-learned.md`, `todo-list.md`, and the
  active feature's `summary.md` section. Each selected lesson must tie back
  to one of four anchors: active todo id, planned todo id, cross-cutting
  constraint, or feature-level concern. Lessons that can't be tied back are
  dropped. Read-only on the source lessons file.

- **New artifact** `workflow-stream/<feature>/implementation/blueprint-lessons.md`,
  with schema (`schemas/blueprint-lessons.schema.yaml`) and init template
  (`templates/blueprint-lessons.md.tmpl`). Main owns artifact init and every
  frontmatter field (`id`, `feature`, `requirements-id`, `lessons-source-mtime`);
  the sub-agent owns only `selected-count` and the body.

- **`mi-apply-impact` Step 1.5**: guards on `lessons-learned.md` existence
  (skip cleanly when absent), runs the filter sub-agent, and clobbers the
  artifact via `frontmatter.sh init` re-run on `Result: blocked` or
  schema-validation failure. The `--force` cleanup path now also removes
  `grounding-report.md` and `blueprint-lessons.md` from `implementation/`
  (allowlisted, not wholesale, to protect any stage-5+ state).

- **`docs/blueprint-regeneration.md` Step A**: main reads
  `blueprint-lessons.md` (when present, `selected-count > 0`) before
  composing requirements. The `codebase-grounder` spawn-prompt template
  gets a new "Lessons from prior PR reviews" reads block pointing at the
  artifact. A new sub-step at the end of Step A backfills
  `requirements-id` into `blueprint-lessons.md` via guarded `frontmatter.sh
  get` + `set`.

- **Codex review wiring** (`/mi-blueprint-review`,
  `/mi-blueprint-review-consistency`, `/mi-blueprint-review-item`): each
  command resolves a `lessons_block` string once via sibling-detection
  against `<file>`'s blueprints/current parent → `../../implementation/blueprint-lessons.md`
  → `selected-count > 0`. The block is passed as a new spawn input to the
  consistency and per-item reviewer sub-agents, which substitute it into
  the new `{{LESSONS_BLOCK}}` placeholder in their prompt templates. Empty
  substitution drops the placeholder line entirely so pre-feature
  rendering is preserved. `/mi-blueprint-review-item` Mode B (stateless
  content, no file anchor) always passes empty.

- **`mi-complete-workflow` archive allowlist**: extended to include
  `blueprint-lessons.md` between `grounding-report.md` and `diagrams/`.
  Historical-snapshot prose updated to match.

### Testing

11-case integration harness at `tests/blueprint-lessons/run.sh` covers
schema validation, template init (including the `!RAW!` sentinel for
integer fields), `--force` cleanup contract, sibling-detection across four
branches, and the archive allowlist. Six manual-test scenarios documented
in `docs/superpowers/plans/2026-05-22-blueprint-lessons-injection-manual-tests.md`
cover the parts requiring a live model invocation (filter relevance
judgment, blocked recovery). All six manual scenarios verified end-to-end
against `feature/test-plugin/` before the release.

### Project doc

`docs/millwright-inspector-project.md` updated: §3.4 tree diagram and
archive prose now list `blueprint-lessons.md`; §8.6 sub-agent profile table
gains a `lessons-filter` row (profile count 13 → 14); §5 Roles × surface
table's `/mi-apply-impact` row mentions `lessons-filter Pre-Step A`.

## 1.2.4 — Blueprints review: tighten `resolved` criterion + reasoning_effort plumbing

Two fixes from the v1.2.3 Scenario-2 (20-item) stress test (REPORT-4).

### F4 — Tightened `resolved` criterion in the reconciliation contract

In REPORT-4's Phase 1 iter 2, codex marked finding F-006 as `resolved` despite
no edit actually addressing it. Likely cause: with whole-file context + an
existing-findings list, the reviewer could rationalize "the broader spec is
now clearer" as resolution even when the finding's `suggested-fix` was never
applied.

Fix: both reviewer prompt templates now require `status: "resolved"` to
include a `resolved_by_change:` field naming the exact edit that addressed
the finding. The instruction is explicit: "if you cannot point at a specific
edit that addresses the finding's `suggested-fix`, the status is
`still-present`, not `resolved`".

Both sub-agents now downgrade `resolved → still-present` if `resolved_by_change`
is missing or empty, as a defensive guard against legacy reviewers that
don't follow the new contract.

### G3 — `--reasoning-effort` plumbing; default `medium`

REPORT-4's full-run cost projection at the agent file's `effort: high` is
~60-80 min wall-clock and ~800k-1M tokens for a 20-item spec. That's wrong
for an auto-fire from stage 2.

Fix: added `--reasoning-effort <low|medium|high>` flag to:
- `/mi-blueprint-review` (orchestrator)
- `/mi-blueprint-review-consistency` (singleton)
- `/mi-blueprint-review-item` (singleton, both modes)

Default is `medium` everywhere. The flag is plumbed through spawn prompts to
both sub-agents (`reasoning_effort` input field) and from there to every
reviewer MCP call. `mi-apply-impact` Step B.5's auto-fire of the orchestrator
inherits the default; no caller change needed.

Note: `effort:` in the agent files' frontmatter (Claude's own reasoning effort)
is unchanged — that controls the sub-agent's orchestration work, not the
reviewer agent's depth.

## 1.2.3 — Blueprints review: iteration-aware depth (comprehensive iter 1, differential iter 2+)

Cuts "discovery" findings — pre-existing ambiguities the reviewer didn't
surface in iter 1 because of v1.2.1's terseness cap, which then appeared as
confusing "new" findings in iter 2 and pushed the loop toward max-iter.

### What changed

- **Both reviewer prompt templates** (`templates/blueprint-reviewer-prompt-{consistency,item}.md.tmpl`):
  Replaced the unconditional "prefer 1-3 findings, cap at 3" instruction with
  iteration-aware depth:
  - **Iter 1 — comprehensive sweep.** Surface EVERY finding that meets the
    "implementations diverge" calibration. No count cap. Missing something here
    means it shows up in iter 2 as a fake-new finding.
  - **Iter 2 or later — differential focus, cap 4 new findings.** Focus on
    re-evaluating existing findings (via the reconciliation contract) and on
    issues the fix step introduced. Pre-existing ambiguities should not appear
    as "new" — they should have been caught in iter 1.

### Why

v1.2.1's terseness cap was a blunt fix for v1.2.0's noisy iter 1. After v1.2.1's
calibration ("two implementations would meaningfully diverge") landed, the noise
was already gone but the cap remained. The cap was now suppressing real findings
in iter 1, which surfaced as "new" findings in iter 2 — looking like cascades
but actually being discoveries.

REPORT-2 (v1.2.1) Phase 1 iter 2 found PAY-001/PAY-004 unknown-event scope
ambiguity. That issue existed in iter-1's file; codex simply didn't flag it
because the cap pushed it below the visible threshold. v1.2.3's comprehensive
iter 1 should catch it up front.

### What this can't fix

True cascades — findings caused by the fixer rewriting content that did not
exist in iter 1 — are unaffected. Those need I4 (inspector-mediated marking)
or structural changes. v1.2.3 only tackles Discovery findings.

## 1.2.2 — Blueprints review: relax stop-on-stable to accept `refined`

Bug-fix release surfaced by the v1.2.1 Scenario-1 re-test (REPORT-2).

### What changed

- **Both reviewer sub-agents** (`agents/blueprint-{consistency,item}-reviewer.md`): the stop-on-stable predicate now reads `every existing has status ∈ {still-present, refined}` instead of the stricter `every existing has status == still-present`. Same change applied to stable-medium-only (clause c).

### Why

In the v1.2.1 re-test, codex sometimes returned `refined` for an existing finding — same underlying issue, sharpened wording. The strict predicate treated `refined` as "not stable", forcing the loop to `max-iter` even though no new findings appeared. `refined` is operationally equivalent to `still-present` for loop-convergence purposes (the reviewer is just polishing, not finding new content).

Verified against the captured iter-2 reviewer responses from REPORT-2: all 4 per-item loops now exit `stable` instead of 2 of 4 hitting `max-iter`. Exit signal is now correctly "loop converged, can't auto-fix" rather than the ambiguous "out of budget".

## 1.2.1 — Blueprints review: convergence + audit-trail fixes from Scenario-1 testing

Polish pass on the v1.2.0 reviewer loop after a manual end-to-end test surfaced
that every loop hit max-iter (the reviewer kept finding new things; the fixer
kept introducing new issues). Tightens reviewer scope, adds early-exit on
convergence, switches to id-based reconciliation, and makes finding ids
lifetime-monotonic.

### What changed

- **Reviewer prompt templates** (`templates/blueprint-reviewer-prompt-{consistency,item}.md.tmpl`):
  - **Tighter scope (I3).** Reviewers now flag ONLY issues where two reasonable
    implementations would meaningfully diverge in observable behavior. Style
    nits and "could be tighter" feedback are out of scope unless they cause
    ambiguity. Per-iteration cap of 3 findings (top-by-severity) keeps loops
    tractable.
  - **Id-based reconciliation (O7).** Reviewer now returns
    `{existing: [...], new: [...]}` instead of a flat findings array. For each
    existing finding (passed in via a new `{{EXISTING_FINDINGS}}` placeholder),
    the reviewer returns `status: still-present | resolved | refined`. The
    sub-agent processes deterministically by id instead of doing fuzzy
    content-similarity match.

- **Reviewer sub-agents** (`agents/blueprint-{consistency,item}-reviewer.md`):
  - **Stop-on-stable (I1).** After iter 2, if the reviewer's `new` array is
    empty AND every existing finding is `still-present`, exit early with
    `Result: partial; reason: stable`. The loop has converged at "these
    findings exist and the fixer can't resolve them" — further iterations
    cost without progress.
  - **Severity-stratified completion (I2).** After iter 2, if no high
    findings (kept or new) AND no new mediums (only stable ones remain),
    exit with `Result: partial; reason: stable-medium`. Inspector tolerance
    for stable mediums is high — surface and continue.
  - Findings/risks now carries a `reason:` line on every partial exit so the
    orchestrator can choose the right user-facing message.

- **Orchestrator `--scope <heading>` flag (O1).** `/mi-blueprint-review` now
  accepts `--scope "Goals (this cycle)"` to restrict per-item enumeration to
  one section. Stage-2 auto-fire (`mi-apply-impact` Step B.5) passes
  `--scope "Goals (this cycle)"` so Planned + Non-goals items aren't reviewed
  per-item. Standalone invocation without `--scope` enumerates everything
  (preserves general-file utility).

- **Lifetime-monotonic F-NNN ids (O2).** New optional `last-finding-id: F-NNN`
  field in `schemas/requirements.schema.yaml`. `scripts/blueprint-review.sh
  alloc-final-id` reads, increments, writes back, and emits the new id
  atomically — id space is now lifetime-monotonic so resolved findings don't
  free up their ids. Bootstraps from existing body F-NNN max when the field
  is absent.

### Migration notes

- v1.2.0 files without `last-finding-id` in frontmatter are auto-handled —
  `alloc-final-id` bootstraps the field on first call after upgrade.
- The reviewer prompt's output shape changed from a JSON array to a JSON
  object. Any external consumer of the reviewer-tool output needs to handle
  both shapes during the transition (the design's only consumers are the
  reviewer sub-agents themselves, which have been updated atomically).

See `feature/test-plugin/reports/findings-and-improvements.md` (gitignored)
for the detailed analysis that motivated this release.

## 1.2.0 — Blueprints review: AI-driven consistency + per-item review

Adds three slash commands and two reviewer sub-agents that use an external coding agent (Codex first) via MCP to review markdown spec files (especially `requirements.md` at stage 2) for cross-item consistency and per-item completeness. Findings live inline in the reviewed file as `<!-- REVIEW-FINDING -->` HTML comments; resolved findings are cleaned up automatically.

### What changed

- **New commands** under `commands/`:
  - `/mi-blueprint-review-consistency <agent> <max-iter> <file>` — whole-file consistency loop.
  - `/mi-blueprint-review-item <agent> <max-iter> <file:item-id | content>` — per-item loop, two modes (file-anchored / stateless).
  - `/mi-blueprint-review <agent> <max-c-iter> <max-i-iter> <file>` — orchestrator: consistency → per-item batched → final consistency.
- **New sub-agents** under `agents/`:
  - `blueprint-consistency-reviewer` — serial; writes the file directly.
  - `blueprint-item-reviewer` — strictly read-only (`tools:` contains only the reviewer MCP tool); returns region replacements via a Payload JSON extension to the sub-agent return contract.
- **New script** `scripts/blueprint-review.sh` with subcommands: `resolve-tool`, `enumerate` (deterministic offset computation from reviewer-supplied `{id, anchor_line, occurrence_index}`), `parse-findings`, `alloc-final-id`, `diff-drift`.
- **Three new templates** under `templates/` for the consistency, per-item, and enumeration reviewer prompts.
- **Stage-2 integration:** `mi-apply-impact` now auto-invokes the orchestrator on `requirements.md` between `config.md` generation and diagram generation. Skipped gracefully when codex MCP is unavailable; handoff message reflects the actual run/skip state.
- **`docs/sub-agent-return-contract.md`** gains a "Payload JSON extension" section documenting the fenced-block pattern for sub-agents that need to hand back structured data.
- **`scripts/doctor.sh`** gains a `mcp:codex` check (non-blocking).
- **`plugin.json`** declares the `codex` MCP server (`codex mcp-server`).

See [`docs/blueprints-review/plan.md`](./docs/blueprints-review/plan.md) and [`docs/blueprints-review/implementation.md`](./docs/blueprints-review/implementation.md) for full design and implementation history.

## 1.1.0 — Folder linking: journal ↔ quest ↔ workflow-stream

ID-based links now tie the three workflow folder trees together, so a quest
cycle can always be traced back to the journal folders it grew from and
forward to the feature folders it produced — even after a folder is renamed
or moved.

### What changed

- **`id.md` folder markers.** Each `journal/<topic>/` and
  `workflow-stream/<feature>/` folder gets an `id.md` carrying a stable UUID
  (frontmatter `id`) that identifies the *folder*. Minted lazily on first use.
- **`reference.md` link table.** Each quest cycle subfolder gets a
  `reference.md` (validated by the new `reference` schema). Its `journal-refs`
  frontmatter array links the cycle to its source journal folders; its
  `feature-refs` array links it to the feature folders it produces.
  `/mi-run` writes `journal-refs` at stage 1; `blueprints.sh ensure-current`
  appends `feature-refs` at stage 2.
- **`scripts/folder-id.sh`.** New script managing `id.md` and `reference.md`:
  `ensure`, `get`, `resolve <id>`, `list`, `init-reference`, `link-feature`.
- **Schemas + validation.** New `folder-id` and `reference` schemas; the
  PostToolUse hook validates `journal/*/id.md`, `workflow-stream/*/id.md`,
  and `quest/*/reference.md`.

Existing workspaces are not migrated: journal folders get an `id.md` the next
time `/mi-run` reads them, and already-finished quest cycles get no
`reference.md`. New cycles get the full treatment.

## 1.0.0 — Rename: "overseer" → "inspector"

**Breaking.** The plugin has been renamed throughout. The reviewer role is now
the *inspector* (previously *overseer*), and the `mo-` command prefix is now
`mi-`. This is a clean break: there are no compatibility shims, aliases, or
migration prompts.

### What changed

- **Plugin identity.** Marketplace name `millwright-overseer` →
  `millwright-inspector`; plugin name `millwright-overseer-development-machine`
  → `millwright-inspector-development-machine`.
- **Commands.** Every `/mo-*` command is now `/mi-*` (e.g. `/mo-run` →
  `/mi-run`, `/mo-init` → `/mi-init`).
- **Data root.** The default workflow data folder is now `millwright-inspector/`
  (was `millwright-overseer/`). There is no fallback to the old folder.
- **Runtime files.** The `progress.md` field `overseer-review-completed` is now
  `inspector-review-completed`; the `config.md` section header
  `## Overseer Additions` is now `## Inspector Additions`; the review file
  `implementation/overseer-review.md` is now `implementation/inspector-review.md`;
  the PR-review report field `overseer-notes` is now `inspector-notes`.
- **Environment / internals.** `MO_DATA_ROOT`/`MO_PLUGIN_ROOT` →
  `MI_DATA_ROOT`/`MI_PLUGIN_ROOT`; internal `mo_*` bash helpers → `mi_*`; the
  `mo:` status prefix and `mo:sync-marker` comment → `mi:`; the status-bar
  wrapper `.claude/mo-stage-info-bar.sh` → `.claude/mi-stage-info-bar.sh`.
  (`CLAUDE_PLUGIN_ROOT` is provided by the Claude Code runtime and is
  unchanged.)

The new plugin does not read or migrate old `millwright-overseer/` data, and
the frontmatter hook rejects writes to the legacy `overseer-review.md` path.

### Migration for existing users

1. Uninstall the old plugin: `/plugin uninstall millwright-overseer-development-machine`
2. Remove the old marketplace: `/plugin marketplace remove millwright-overseer`
3. Re-add the marketplace: `/plugin marketplace add <repo>`
4. Install the new plugin: `/plugin install millwright-inspector-development-machine@millwright-inspector`
5. Start fresh with a `millwright-inspector/` data root.

To carry forward in-flight data, `mv millwright-overseer millwright-inspector`
manually and hand-edit any `progress.md` and `config.md` so the field and
section-header names match the new schema — the plugin will not migrate them
and will reject malformed files.

Status-bar users re-run `/mi-init-status-bar` after upgrading.

### New home

The plugin now lives at a new repository:
https://github.com/Eminakkoc/Millwright-Inspector-Development-Machine
The `marketplace.json` `homepage` field points there.

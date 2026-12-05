#!/usr/bin/env bash
# progress.sh — manage progress.md (central workflow state) inside the
# active quest cycle's subfolder, resolved via quest/active.md →
# millwright-inspector/quest/<slug>/progress.md.
#
# The file tracks the feature queue, completed features, and the currently
# active feature's runtime state. Activation is two-step: finish sets the
# active block to null; activate pops queue[0] into a fresh active block.
#
# Usage:
#   progress.sh init [--auto] <todo-list-id> <feature1> [<feature2> ...]  # stage 1: scaffold
#   progress.sh activate                     # stage 2: pop queue[0] into active; pins the
#                                            # cycle's mode as feature-mode (and
#                                            # auto-planning-mode as feature-planning-mode)
#   progress.sh finish                       # stage 8: active -> completed, active=null
#   progress.sh requeue                      # abort --drop-feature=requeue: active -> end of queue, active=null
#   progress.sh reset                        # abort recovery: keep feature+branch (and the
#                                            # pinned feature-mode / feature-planning-mode),
#                                            # reset other active fields
#   progress.sh reorder <feature1> [<feature2> ...]  # stage 1.5: rewrite queue order;
#                                                    # new order MUST be a permutation of the
#                                                    # existing queue (same set of features —
#                                                    # no extras, no missing, no duplicates).
#                                                    # Errors if active is non-null.
#   progress.sh enqueue <feature1> [<feature2> ...]  # mid-cycle re-entry (Finding 6):
#                                                    # append features to the queue while
#                                                    # active is null. Refuses duplicates against
#                                                    # the union of queue + completed + active.feature.
#                                                    # Errors if active is non-null.
#
#   progress.sh get-active                   # prints active.feature or "null"
#   progress.sh queue-remaining              # prints queue entries, one per line
#
#   progress.sh get-top <field>              # reads a TOP-LEVEL field (e.g. auto-mode,
#                                            # 'completed-branches[]'); works when active is null;
#                                            # prints "null" when absent.
#   progress.sh set-top <field>=<value> ...  # writes TOP-LEVEL field(s) atomically; works when
#                                            # active is null. Refuses active|queue|completed|id|
#                                            # todo-list-id. Same pipeline as `set`: worktree guard
#                                            # (no-op when active is null) → temp file → schema
#                                            # validate → atomic rename.
#
#   progress.sh get <field>                  # reads active.<field>; errors if active is null
#   progress.sh set <field>=<value> ...      # writes active.<field>(s) atomically; errors if
#                                            # active is null. All fields are validated first
#                                            # (immutable-field rejection, duplicate-field rejection,
#                                            # yaml.safe_load value parsing); the candidate state is
#                                            # written to a same-directory temp file, validated
#                                            # against the progress schema, and atomically renamed
#                                            # over progress.md. Single-field behavior is identical
#                                            # to the legacy per-field loop.
#   progress.sh advance <expected-stage>     # increments active.current-stage if it matches
#   progress.sh advance-to <expected-current> <target> [--set field=value]...
#                                            # atomic stage skip-transition. expected-current must
#                                            # equal active.current-stage; target must be one of the
#                                            # whitelisted skip pairs (2→5, 3→5, 5→7, 6→7). Adjacent
#                                            # transitions stay with `advance`. --set field=value pairs
#                                            # are applied in the same atomic write as the stage update;
#                                            # current-stage is rejected from --set (the helper owns it),
#                                            # immutable fields are rejected, duplicate --set fields are
#                                            # rejected, all values parse via yaml.safe_load. Same write
#                                            # pipeline as `set`: validate → temp file → schema validate
#                                            # → atomic rename.
#
#   progress.sh add-clear-recommendation <id>
#                                            # idempotent append to active.clear-recommendations.
#                                            # <id> must be a within-feature gate identifier
#                                            # (stage-2-to-3 | stage-5-to-6); the schema enum
#                                            # gate rejects others. No-op when <id> is already
#                                            # present. Goes through the same set pipeline
#                                            # (worktree guard → temp file → schema validate →
#                                            # atomic rename) so a sibling worktree cannot write
#                                            # the field. Errors if active is null.
#   progress.sh has-clear-recommendation <id>
#                                            # exit 0 if <id> is present in
#                                            # active.clear-recommendations; exit 1 otherwise.
#                                            # No-op-style read; missing/null array is treated as
#                                            # empty (returns 1 for any <id>). Errors if active is null.
#
#   progress.sh check-worktree               # pre-flight: errors if the current working tree is
#                                            # not the one that activated the cycle. No-op when
#                                            # active is null or the fingerprint isn't recorded
#                                            # (cycles activated before the worktree-fingerprint
#                                            # change shipped). Mutating commands above call the
#                                            # same guard internally; this entry-point exists so
#                                            # command markdowns can fail fast pre-implementation.
#
#   progress.sh check-feature-test-pin <ft-name> <feature1> [<feature2> ...]
#                                            # stage-1.5 validation. Exit 0 when <ft-name>
#                                            # is absent from the order or is its last
#                                            # element; exit 3 otherwise. Reads no files and
#                                            # writes nothing — `reorder`'s permutation-only
#                                            # contract is deliberately left unchanged.
#
# Worktree fingerprint:
#   The active block records `worktree-path`, `git-common-dir`, and
#   `git-worktree-dir` at activation time (stage 2). Every state-mutating
#   command compares the current working tree to those values and refuses
#   on mismatch. This protects two `git worktree add` checkouts that
#   share the same data_root from clobbering each other's active state.

set -euo pipefail
source "$(dirname "$0")/internal/common.sh"

# progress.md lives inside the active quest cycle's subfolder; resolve it
# every call so the path tracks the active-quest pointer.
progress_file() { mi_progress_file; }

require_file() {
  local file="$1"
  [[ -f "$file" ]] || mi_die "progress.md not found at $file (run /mi-run first)"
}

require_active() {
  local file="$1"
  local a; a="$(mi_fm_get "$file" active)"
  [[ "$a" != "null" && -n "$a" ]] || mi_die "no active feature (active is null — run 'progress.sh activate' first)"
}

cmd="${1:-}"; shift || true

case "$cmd" in
  init)
    init_auto=0
    if [[ "${1:-}" == "--auto" ]]; then init_auto=1; shift; fi
    todo_list_id="${1:?todo-list-id required}"; shift
    [[ $# -gt 0 ]] || mi_die "at least one feature required"
    dest="$(progress_file)"
    [[ ! -f "$dest" ]] || mi_die "progress.md already exists: $dest"
    "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" init progress "$dest" \
      "TODO_LIST_ID=$todo_list_id"
    # Populate queue from args.
    mi_py - "$dest" "$init_auto" "$@" <<'PYEOF'
import sys, re, yaml
path, init_auto, *features = sys.argv[1:]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
fm = yaml.safe_load(m.group(1)) or {}
fm['queue'] = list(features)
if init_auto == '1':
    fm['auto-mode'] = True
with open(path, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
PYEOF
    "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$dest" progress >/dev/null
    mi_info "progress initialized with $# features in queue"
    ;;

  activate)
    dest="$(progress_file)"
    require_file "$dest"
    # Capture the worktree fingerprint up front so the active block records
    # which working tree owns the cycle. Subsequent state mutations are gated
    # on a match via mi_assert_worktree_match (common.sh).
    git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
      || mi_die "progress.sh activate must run inside a git working tree (current dir: $PWD)"
    # Normalized (C:/… on Windows, unchanged elsewhere) so the recorded and
    # fresh values compare equal however bash or Python spelled them.
    wt_path="$(mi_path_norm "$PWD")"
    git_common_dir="$(mi_path_norm "$(cd "$(git rev-parse --git-common-dir)" && pwd)")"
    git_worktree_dir="$(mi_path_norm "$(cd "$(git rev-parse --git-dir)" && pwd)")"
    activation_id="$("${MI_PLUGIN_ROOT}/scripts/uuid.sh")"
    mi_py - "$dest" "$wt_path" "$git_common_dir" "$git_worktree_dir" "$activation_id" <<'PYEOF'
import sys, re, yaml
path, wt_path, git_common_dir, git_worktree_dir, activation_id = sys.argv[1:]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
fm = yaml.safe_load(m.group(1)) or {}
if fm.get('active') is not None:
    sys.stderr.write(f"error: active already set to feature={fm['active'].get('feature')}\n")
    sys.exit(1)
if not fm.get('queue'):
    sys.stderr.write("error: queue is empty — nothing to activate\n")
    sys.exit(1)
feat = fm['queue'].pop(0)
# Pin the cycle's mode (auto wins over express) so a switch made while this
# feature is active reaches only the next todo item.
if fm.get('auto-mode') is True:
    feature_mode = 'auto'
elif fm.get('express-mode') is True:
    feature_mode = 'express'
else:
    feature_mode = 'default'
fm['active'] = {
    'feature': feat,
    'branch': None,
    'current-stage': 2,
    'sub-flow': 'none',
    'base-commit': None,
    'execution-mode': 'none',
    'planning-mode': 'none',
    'review-mode': 'none',
    'review-mode-suggestion': 'none',
    'diagram-prompt': 'auto' if fm.get('auto-mode') is True else 'prompt',
    'diagram-rendering': 'never',
    'implementation-diagrams-skipped': False,
    'implementation-completed': False,
    'inspector-review-completed': False,
    'manual-test-state': 'none',
    'manual-test-failure-policy': 'none',
    'feature-mode': feature_mode,
    'worktree-path': wt_path,
    'git-common-dir': git_common_dir,
    'git-worktree-dir': git_worktree_dir,
    'activation-id': activation_id,
}
if fm.get('auto-planning-mode') is not None:
    fm['active']['feature-planning-mode'] = fm['auto-planning-mode']
with open(path, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
print(feat)
PYEOF
    "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$dest" progress >/dev/null
    ;;

  finish)
    # Finalize the active feature: move active.feature to completed[] and set
    # active=null. Phase 5.5 of the context-optimization plan adds an optional
    # `--set field=value` pair pattern (mirroring `advance-to`) so callers can
    # bundle a top-level field write with the finalize transition in one
    # atomic file update. Useful when stage-8 wants to set a top-level flag
    # alongside finalization without a separate `progress.sh set` call.
    #
    # Note: --set targets TOP-LEVEL fields only. The active block is being
    # torn down here, so writes inside `active.*` are meaningless.
    set_args=()
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --set)
          [[ $# -ge 2 ]] || mi_die "finish: --set requires field=value"
          set_args[${#set_args[@]}]="$2"
          shift 2
          ;;
        --set=*)
          set_args[${#set_args[@]}]="${1#--set=}"
          shift
          ;;
        *)
          mi_die "finish: unknown argument: $1 (expected --set field=value)"
          ;;
      esac
    done

    dest="$(progress_file)"
    require_file "$dest"
    require_active "$dest"
    mi_assert_worktree_match
    mi_py - "$dest" "${MI_PLUGIN_ROOT}/scripts/internal" "${set_args[@]:-}" <<'PYEOF'
import sys, re, yaml
path = sys.argv[1]
sys.path.insert(0, sys.argv[2])
from progress_top import apply_top_sets
extra_sets = sys.argv[3:]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
fm = yaml.safe_load(m.group(1)) or {}
active = fm['active']
fm.setdefault('completed', []).append(active['feature'])
branch = active.get('branch')
if branch:
    cb = fm.get('completed-branches') or []
    if branch not in cb:
        cb.append(branch)
    fm['completed-branches'] = cb
fm['active'] = None
# Apply any --set field=value pairs to top-level fields — same rules as
# set-top (shared helper): active.* and protected fields are refused.
apply_top_sets(fm, [kv for kv in extra_sets if kv], 'finish --set')
with open(path, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
print(active['feature'])
PYEOF
    "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$dest" progress >/dev/null
    ;;

  requeue)
    dest="$(progress_file)"
    require_file "$dest"
    require_active "$dest"
    mi_assert_worktree_match
    mi_py - "$dest" <<'PYEOF'
import sys, re, yaml
path = sys.argv[1]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
fm = yaml.safe_load(m.group(1)) or {}
active = fm['active']
fm.setdefault('queue', []).append(active['feature'])
fm['active'] = None
with open(path, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
print(active['feature'])
PYEOF
    "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$dest" progress >/dev/null
    ;;

  reset)
    dest="$(progress_file)"
    require_file "$dest"
    require_active "$dest"
    mi_assert_worktree_match
    activation_id="$("${MI_PLUGIN_ROOT}/scripts/uuid.sh")"
    mi_py - "$dest" "$activation_id" <<'PYEOF'
import sys, re, yaml
path, activation_id = sys.argv[1], sys.argv[2]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
fm = yaml.safe_load(m.group(1)) or {}
old = fm['active']
# A reset feature stays in the mode it started in: seed diagram-prompt from
# its pinned feature-mode, or from the live switch for a pre-1.19.0 record.
mode = old.get('feature-mode') or ('auto' if fm.get('auto-mode') is True else 'default')
fm['active'] = {
    'feature': old['feature'],
    'branch': old.get('branch'),
    'current-stage': 2,
    'sub-flow': 'none',
    'base-commit': None,
    'execution-mode': 'none',
    'planning-mode': 'none',
    'review-mode': 'none',
    'review-mode-suggestion': 'none',
    'diagram-prompt': 'auto' if mode == 'auto' else 'prompt',
    'diagram-rendering': 'never',
    'implementation-diagrams-skipped': False,
    'implementation-completed': False,
    'inspector-review-completed': False,
    'manual-test-state': 'none',
    'manual-test-failure-policy': 'none',
    'worktree-path': old.get('worktree-path'),
    'git-common-dir': old.get('git-common-dir'),
    'git-worktree-dir': old.get('git-worktree-dir'),
    'activation-id': activation_id,
}
for key in ('feature-mode', 'feature-planning-mode'):
    if old.get(key) is not None:
        fm['active'][key] = old[key]
with open(path, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
PYEOF
    "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$dest" progress >/dev/null
    mi_info "reset active feature (feature + branch preserved)"
    ;;

  enqueue)
    [[ $# -gt 0 ]] || mi_die "at least one feature required"
    dest="$(progress_file)"
    require_file "$dest"
    mi_py - "$dest" "$@" <<'PYEOF'
import sys, re, yaml
path, *new_features = sys.argv[1:]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
fm = yaml.safe_load(m.group(1)) or {}
# enqueue is a mid-cycle re-entry / pre-flight operation; reject if a feature is active.
if fm.get('active') is not None:
    sys.stderr.write(
        f"error: cannot enqueue while a feature is active "
        f"(feature={fm['active'].get('feature')}). "
        f"Wait for the active feature to finish (or run /mi-abort-workflow) first.\n"
    )
    sys.exit(1)
existing_queue = list(fm.get('queue', []))
completed = list(fm.get('completed', []))
known = set(existing_queue) | set(completed)
new_list = list(new_features)
# Refuse duplicates within the new args.
if len(new_list) != len(set(new_list)):
    seen = set()
    dups = []
    for feat in new_list:
        if feat in seen and feat not in dups:
            dups.append(feat)
        seen.add(feat)
    sys.stderr.write(f"error: duplicate features in enqueue args: {', '.join(dups)}\n")
    sys.exit(1)
# Refuse features already in queue or completed.
collisions = sorted(set(new_list) & known)
if collisions:
    in_queue = [f for f in collisions if f in existing_queue]
    in_done  = [f for f in collisions if f in completed]
    parts = []
    if in_queue:
        parts.append(f"already in queue: {', '.join(in_queue)}")
    if in_done:
        parts.append(f"already completed: {', '.join(in_done)}")
    sys.stderr.write(
        "error: enqueue refuses duplicates.\n"
        f"  problems: {'; '.join(parts)}\n"
    )
    sys.exit(1)
fm['queue'] = existing_queue + new_list
with open(path, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
print(f"mi: enqueued {len(new_list)} feature(s); queue is now: {', '.join(fm['queue'])}", file=sys.stderr)
PYEOF
    "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$dest" progress >/dev/null
    ;;

  reorder)
    [[ $# -gt 0 ]] || mi_die "at least one feature required"
    dest="$(progress_file)"
    require_file "$dest"
    mi_py - "$dest" "$@" <<'PYEOF'
import sys, re, yaml
path, *new_order = sys.argv[1:]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
fm = yaml.safe_load(m.group(1)) or {}
# reorder is a stage-1.5 operation; reject if a feature is already active.
if fm.get('active') is not None:
    sys.stderr.write(
        f"error: cannot reorder while a feature is active "
        f"(feature={fm['active'].get('feature')}). "
        f"Reorder is a stage-1.5 operation; use /mi-abort-workflow first if needed.\n"
    )
    sys.exit(1)
existing = list(fm.get('queue', []))
existing_set = set(existing)
new_list = list(new_order)
new_set = set(new_list)
# Check for duplicates in the new order.
if len(new_list) != len(new_set):
    seen = set()
    dups = []
    for f in new_list:
        if f in seen and f not in dups:
            dups.append(f)
        seen.add(f)
    sys.stderr.write(f"error: duplicate features in new order: {', '.join(dups)}\n")
    sys.exit(1)
# Check the new order is a permutation of the existing queue.
if existing_set != new_set:
    missing = sorted(existing_set - new_set)
    extra = sorted(new_set - existing_set)
    msg_parts = []
    if missing:
        msg_parts.append(f"missing from new order: {', '.join(missing)}")
    if extra:
        msg_parts.append(f"not in existing queue: {', '.join(extra)}")
    sys.stderr.write(
        "error: new order must be a permutation of the existing queue.\n"
        f"  existing: {', '.join(existing) if existing else '(empty)'}\n"
        f"  problems: {'; '.join(msg_parts)}\n"
    )
    sys.exit(1)
# No-op short-circuit: leave file untouched if order is unchanged.
if existing == new_list:
    sys.stderr.write("mi: reorder is a no-op (queue order unchanged)\n")
    sys.exit(0)
fm['queue'] = new_list
with open(path, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
print(f"mi: queue reordered to: {', '.join(new_list)}", file=sys.stderr)
PYEOF
    "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$dest" progress >/dev/null
    ;;

  get-active)
    dest="$(progress_file)"
    require_file "$dest"
    mi_fm_get "$dest" '.active.feature'
    ;;

  queue-remaining)
    dest="$(progress_file)"
    require_file "$dest"
    mi_fm_get "$dest" '.queue[]'
    ;;

  get-top)
    field="${1:?field required}"
    dest="$(progress_file)"
    require_file "$dest"
    mi_fm_get "$dest" ".${field}"
    ;;

  set-top)
    [[ $# -gt 0 ]] || mi_die "at least one field=value required"
    dest="$(progress_file)"
    require_file "$dest"
    mi_assert_worktree_match
    tmp="$(mktemp "$(dirname "$dest")/progress.md.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT
    if ! mi_py - "$dest" "$tmp" "${MI_PLUGIN_ROOT}/scripts/internal" "$@" <<'PYEOF'; then
import sys, re, yaml
path, tmp = sys.argv[1], sys.argv[2]
sys.path.insert(0, sys.argv[3])
from progress_top import apply_top_sets
kvs = sys.argv[4:]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
if not m:
    sys.stderr.write(f"error: progress.sh set-top: {path} has no frontmatter block\n")
    sys.exit(1)
fm = yaml.safe_load(m.group(1)) or {}
apply_top_sets(fm, kvs, 'set-top')
with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
PYEOF
      exit 1
    fi
    if ! "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$tmp" progress >/dev/null; then
      mi_die "progress.sh set-top: candidate state failed schema validation; original file unchanged"
    fi
    mv "$tmp" "$dest"
    trap - EXIT
    ;;

  get)
    field="${1:?field required}"
    dest="$(progress_file)"
    require_file "$dest"
    require_active "$dest"
    mi_fm_get "$dest" ".active.${field}"
    ;;

  set)
    [[ $# -gt 0 ]] || mi_die "at least one field=value required"
    dest="$(progress_file)"
    require_file "$dest"
    require_active "$dest"
    mi_assert_worktree_match
    # Batched implementation: validate every field first (immutable rejection,
    # duplicate rejection, value parsing), build the candidate state in one
    # Python pass, write to a same-directory temp file, schema-validate the
    # temp, then atomically rename it over progress.md. Avoids half-written
    # states (e.g., base-commit captured but history-baseline-version missing)
    # and invalid-destination states from typo'd field names.
    tmp="$(mktemp "$(dirname "$dest")/progress.md.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT
    if ! mi_py - "$dest" "$tmp" "$@" <<'PYEOF'; then
import sys, re, yaml
path, tmp = sys.argv[1], sys.argv[2]
kvs = sys.argv[3:]

IMMUTABLE = {'worktree-path', 'git-common-dir', 'git-worktree-dir'}
# `activation-id` is immutable after activate, BUT a missing→set transition
# is allowed exactly once (the backfill path for cycles activated before the
# field existed).
CONDITIONALLY_IMMUTABLE = {'activation-id'}

# Read existing state first so the conditional-immutability check can see it.
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
if not m:
    sys.stderr.write(f"error: progress.sh set: {path} has no frontmatter block\n")
    sys.exit(1)
fm = yaml.safe_load(m.group(1)) or {}
if fm.get('active') is None:
    sys.stderr.write("error: progress.sh set: active is null (require_active should have caught this)\n")
    sys.exit(1)

seen = set()
parsed_kvs = []
for kv in kvs:
    if '=' not in kv:
        sys.stderr.write(f"error: progress.sh set: invalid field=value: {kv!r}\n")
        sys.exit(1)
    field, value = kv.split('=', 1)
    if field in IMMUTABLE:
        sys.stderr.write(f"error: progress.sh set: {field} is immutable after activate (captured at stage 2)\n")
        sys.exit(1)
    if field in CONDITIONALLY_IMMUTABLE:
        existing = fm['active'].get(field)
        if existing is not None:
            sys.stderr.write(f"error: progress.sh set: {field} is immutable after activate (already set; missing→set backfill exception does not apply)\n")
            sys.exit(1)
    if field in seen:
        sys.stderr.write(f"error: progress.sh set: duplicate field {field!r} in args\n")
        sys.exit(1)
    seen.add(field)
    try:
        parsed_value = yaml.safe_load(value)
    except yaml.YAMLError:
        parsed_value = value
    parsed_kvs.append((field, parsed_value))

for field, parsed_value in parsed_kvs:
    fm['active'][field] = parsed_value
with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
PYEOF
      exit 1
    fi
    if ! "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$tmp" progress >/dev/null; then
      mi_die "progress.sh set: candidate state failed schema validation; original file unchanged"
    fi
    mv "$tmp" "$dest"
    trap - EXIT
    ;;

  add-clear-recommendation)
    id="${1:?clear-recommendation id required (stage-2-to-3 | stage-5-to-6)}"
    dest="$(progress_file)"
    require_file "$dest"
    require_active "$dest"
    mi_assert_worktree_match
    # Idempotent append to active.clear-recommendations. Goes through the same
    # set pipeline as `set`: read → mutate → temp file → schema validate →
    # atomic rename. The schema's enum on items rejects unknown ids.
    tmp="$(mktemp "$(dirname "$dest")/progress.md.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT
    if ! mi_py - "$dest" "$tmp" "$id" <<'PYEOF'; then
import sys, re, yaml
path, tmp, new_id = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
if not m:
    sys.stderr.write(f"error: progress.sh add-clear-recommendation: {path} has no frontmatter block\n")
    sys.exit(1)
fm = yaml.safe_load(m.group(1)) or {}
if fm.get('active') is None:
    sys.stderr.write("error: progress.sh add-clear-recommendation: active is null\n")
    sys.exit(1)
arr = fm['active'].get('clear-recommendations') or []
if new_id in arr:
    # Idempotent — re-emit unchanged content so the temp+rename pipeline still
    # runs validation and atomic-replaces the file (cheap and consistent with
    # the other set-style mutators).
    pass
else:
    arr.append(new_id)
    fm['active']['clear-recommendations'] = arr
with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
PYEOF
      exit 1
    fi
    if ! "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$tmp" progress >/dev/null; then
      mi_die "progress.sh add-clear-recommendation: candidate state failed schema validation; original file unchanged"
    fi
    mv "$tmp" "$dest"
    trap - EXIT
    ;;

  has-clear-recommendation)
    id="${1:?clear-recommendation id required (stage-2-to-3 | stage-5-to-6)}"
    dest="$(progress_file)"
    require_file "$dest"
    require_active "$dest"
    # Pure read — no worktree guard (matches `get`'s pattern; siblings are
    # allowed to read state).
    mi_py - "$dest" "$id" <<'PYEOF'
import sys, re, yaml
path, query_id = sys.argv[1], sys.argv[2]
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
if not m:
    sys.stderr.write(f"error: progress.sh has-clear-recommendation: {path} has no frontmatter block\n")
    sys.exit(2)
fm = yaml.safe_load(m.group(1)) or {}
active = fm.get('active') or {}
arr = active.get('clear-recommendations') or []
sys.exit(0 if query_id in arr else 1)
PYEOF
    ;;

  advance)
    expected="${1:?expected current-stage required}"
    dest="$(progress_file)"
    require_file "$dest"
    require_active "$dest"
    mi_assert_worktree_match
    current="$(mi_fm_get "$dest" '.active.current-stage')"
    if [[ "$current" != "$expected" ]]; then
      mi_die "stage mismatch: active.current-stage=$current, advance expected $expected"
    fi
    next=$((expected + 1))
    mi_py - "$dest" "$next" <<'PYEOF'
import sys, re, yaml
path, next_stage = sys.argv[1], int(sys.argv[2])
with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
fm = yaml.safe_load(m.group(1)) or {}
fm['active']['current-stage'] = next_stage
with open(path, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
PYEOF
    "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$dest" progress >/dev/null
    mi_info "advanced to stage $next"
    ;;

  advance-to)
    expected="${1:?expected current-stage required}"; shift
    target="${1:?target stage required}"; shift
    # Stage-pair whitelist: only these skip-transitions are legal. Adjacent
    # transitions must use `advance` (which catches typo'd targets via the
    # off-by-one check). The whitelist exists so the dispatcher's intentional
    # skips (2→5 for a feature-test entry, whose abbreviated pipeline has no
    # blueprint or planning stage; 3→5 after stage-4 collapses into the Resume
    # Handler; 5→7 on the no-findings approve path; 6→7 on the review-resume
    # finalize path) can't be confused with arbitrary stage jumps.
    case "${expected}-${target}" in
      2-5|3-5|5-7|6-7) ;;
      *)
        mi_die "advance-to: stage transition ${expected} → ${target} not in whitelist (allowed: 2→5, 3→5, 5→7, 6→7). Adjacent transitions use 'advance'."
        ;;
    esac
    # Parse --set field=value args (zero or more).
    set_args=()
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --set)
          [[ $# -ge 2 ]] || mi_die "advance-to: --set requires field=value"
          set_args[${#set_args[@]}]="$2"
          shift 2
          ;;
        --set=*)
          set_args[${#set_args[@]}]="${1#--set=}"
          shift
          ;;
        *)
          mi_die "advance-to: unknown argument: $1 (expected --set field=value)"
          ;;
      esac
    done
    dest="$(progress_file)"
    require_file "$dest"
    require_active "$dest"
    mi_assert_worktree_match
    tmp="$(mktemp "$(dirname "$dest")/progress.md.XXXXXX")"
    trap 'rm -f "$tmp"' EXIT
    # Build the python args list explicitly so empty set_args expansion works
    # under bash 3.2 (which trips on "${set_args[@]+...}" idioms).
    py_args=("$dest" "$tmp" "$expected" "$target")
    if [[ ${#set_args[@]} -gt 0 ]]; then
      for kv in "${set_args[@]}"; do py_args[${#py_args[@]}]="$kv"; done
    fi
    if ! mi_py - "${py_args[@]}" <<'PYEOF'; then
import sys, re, yaml
path, tmp, expected_str, target_str = sys.argv[1:5]
kvs = sys.argv[5:]
expected = int(expected_str)
target = int(target_str)

IMMUTABLE = {'worktree-path', 'git-common-dir', 'git-worktree-dir'}
CONDITIONALLY_IMMUTABLE = {'activation-id'}

with open(path, encoding='utf-8') as f:
    content = f.read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', content, re.DOTALL)
if not m:
    sys.stderr.write(f"error: advance-to: {path} has no frontmatter block\n")
    sys.exit(1)
fm = yaml.safe_load(m.group(1)) or {}
if fm.get('active') is None:
    sys.stderr.write("error: advance-to: active is null (require_active should have caught this)\n")
    sys.exit(1)

seen = set()
parsed_kvs = []
for kv in kvs:
    if '=' not in kv:
        sys.stderr.write(f"error: advance-to: invalid --set field=value: {kv!r}\n")
        sys.exit(1)
    field, value = kv.split('=', 1)
    if field == 'current-stage':
        sys.stderr.write("error: advance-to: --set may not target current-stage (the helper owns that field)\n")
        sys.exit(1)
    if field in IMMUTABLE:
        sys.stderr.write(f"error: advance-to: {field} is immutable after activate (captured at stage 2)\n")
        sys.exit(1)
    if field in CONDITIONALLY_IMMUTABLE:
        existing = fm['active'].get(field)
        if existing is not None:
            sys.stderr.write(f"error: advance-to: {field} is immutable after activate (already set; missing→set backfill exception does not apply)\n")
            sys.exit(1)
    if field in seen:
        sys.stderr.write(f"error: advance-to: duplicate --set field {field!r}\n")
        sys.exit(1)
    seen.add(field)
    try:
        parsed_value = yaml.safe_load(value)
    except yaml.YAMLError:
        parsed_value = value
    parsed_kvs.append((field, parsed_value))
current = fm['active'].get('current-stage')
if current != expected:
    sys.stderr.write(f"error: advance-to: stage mismatch — active.current-stage={current}, expected {expected}\n")
    sys.exit(1)

fm['active']['current-stage'] = target
for field, parsed_value in parsed_kvs:
    fm['active'][field] = parsed_value
with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
    f.write('---\n')
    f.write(yaml.safe_dump(fm, default_flow_style=False, sort_keys=False))
    f.write('---\n')
    f.write(m.group(2))
PYEOF
      exit 1
    fi
    if ! "${MI_PLUGIN_ROOT}/scripts/frontmatter.sh" validate "$tmp" progress >/dev/null; then
      mi_die "advance-to: candidate state failed schema validation; original file unchanged"
    fi
    mv "$tmp" "$dest"
    trap - EXIT
    mi_info "advanced from stage $expected to stage $target"
    ;;

  check-worktree)
    # Public pre-flight gate. Fails with a guidance message when the
    # current working tree is not the one that activated the active
    # feature. No-op when active is null or fingerprint absent.
    mi_assert_worktree_match
    ;;

  check-feature-test-pin)
    ft_name="${1:?feature-test name required}"
    shift
    [[ $# -gt 0 ]] || mi_die "check-feature-test-pin: at least one feature in the order required"
    order=("$@")
    found=0
    for f in "${order[@]}"; do
      if [[ "$f" == "$ft_name" ]]; then
        found=1
      fi
    done
    if [[ "$found" -eq 0 ]]; then
      echo "mi: '$ft_name' is not in the given order; nothing to pin" >&2
      exit 0
    fi
    last="${order[$(( ${#order[@]} - 1 ))]}"
    if [[ "$last" == "$ft_name" ]]; then
      echo "mi: pin OK — '$ft_name' is last" >&2
      exit 0
    fi
    echo "error: '$ft_name' must be last in the queue order, but '$last' is." >&2
    echo "       The feature-test entry exercises the assembled result of every ordinary" >&2
    echo "       feature in this cycle, so it cannot run before them. This is a structural" >&2
    echo "       constraint, not a priority judgement." >&2
    echo "       Given order: ${order[*]}" >&2
    exit 3
    ;;

  *)
    echo "usage: progress.sh {init|activate|finish|requeue|reset|reorder|enqueue|get-active|queue-remaining|get-top|set-top|get|set|advance|advance-to|check-worktree|check-feature-test-pin} ..." >&2
    exit 2
    ;;
esac

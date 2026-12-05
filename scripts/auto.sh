#!/usr/bin/env bash
# auto.sh — auto-mode helper (1.9.0). One tested home for the on/off check,
# the audit trail every auto-answered prompt emits, the /mi-auto switch,
# automatic feature-branch creation and the stage-6 approve guard.
#
# Spec: docs/superpowers/specs/2026-09-25-auto-mode-design.md
#
# Modes (1.19.0). A cycle runs in one of default, auto or express, derived
# from two top-level switches: auto-mode true → auto; else express-mode true →
# express; else default. `progress.sh activate` pins that mode on the feature
# as active.feature-mode, and every check made while a feature is active reads
# the pinned copy, so a switch made mid-feature reaches only the next todo
# item. A feature activated before 1.19.0 has no feature-mode and follows the
# live auto-mode switch.
#
# Usage:
#   auto.sh is-on                                   # exit 0 when the mode in force is auto or
#                                                 # express (1.19.0): the active feature's pinned
#                                                 # mode, or between features the cycle's mode;
#                                                 # 1 otherwise (no cycle / missing field /
#                                                 # unreadable = off). Express-only answers check
#                                                 # `progress.sh get feature-mode`, not this.
#   auto.sh answer "<prompt>" "<answer>" [--cmd <cmd>]
#                                                 # prints `auto: <prompt> → <answer>` and appends
#                                                 # an `auto-answer` ledger row (stage = active
#                                                 # current-stage, or `-` between features).
#                                                 # A ledger failure only warns.
#   auto.sh switch on <brainstorming|direct|auto> # /mi-auto backend. `on` requires the
#   auto.sh switch off|status                     # planning mode, so turning auto mode on
#                                                 # always records the inspector's choice;
#                                                 # it also turns express off. `status`
#                                                 # reports the cycle's auto switch alone.
#   auto.sh express-switch [on|off]               # /mi-express backend. The argument, trimmed,
#                                                 # must be exactly on, off or empty (status);
#                                                 # anything else prints the usage line and
#                                                 # changes nothing. `on` also turns auto off
#                                                 # and prints the auto_clear note every time.
#                                                 # A switch made while a feature is active
#                                                 # (either command) writes only the cycle
#                                                 # switches and prints the next-item line.
#   auto.sh mode                                  # prints the mode in force: default, auto or
#                                                 # express — the active feature's pinned mode
#                                                 # while one is active (a pre-1.19.0 record:
#                                                 # the live auto switch), else the cycle's
#                                                 # mode; default when no cycle is active.
#   auto.sh planning-mode                         # prints the stage-3 planning mode auto mode
#                                                 # uses. Express (active feature pinned express,
#                                                 # or between features the cycle's mode):
#                                                 # always direct, ahead of any pick.
#                                                 # Active feature: its own stage-2 pick,
#                                                 # else feature-planning-mode, else
#                                                 # brainstorming (pre-1.19.0 record: the live
#                                                 # auto-planning-mode). Between features:
#                                                 # auto-planning-mode, else brainstorming.
#                                                 # `auto` means: judge each feature by size.
#   auto.sh create-branch <slug> <config.md>      # dirty tracked tree (data root excluded) →
#                                                 # exit 3; else creates feat/<slug> (or -2, -3,
#                                                 # ...), switches to it, rewrites config.md's
#                                                 # ## GIT BRANCH section to one bare branch
#                                                 # line, prints the created-branch line, and
#                                                 # logs an auto-answer ledger row.
#   auto.sh approve-guard <feature>               # exit 0 when every ### IR-NNN block is
#                                                 # scope fix/re-implement + status fixed and
#                                                 # no deferred question is still open;
#                                                 # else exit 1 and list the offenders needing
#                                                 # your look (or "inspector-review.md missing").

set -euo pipefail
source "$(dirname "$0")/internal/common.sh"

PROG="${MI_PLUGIN_ROOT}/scripts/progress.sh"
LEDGER="${MI_PLUGIN_ROOT}/scripts/ledger.sh"

auto_planning_mode() {
  local v
  v="$("$PROG" get-top auto-planning-mode 2>/dev/null)" || v=""
  case "$v" in
    brainstorming|direct|auto) echo "$v" ;;
    *) echo brainstorming ;;
  esac
}

active_feature() {
  "$PROG" get-active 2>/dev/null || echo null
}

has_active() {
  local a
  a="$(active_feature)"
  [[ -n "$a" && "$a" != "null" ]]
}

# The cycle's mode from its two switches; auto wins when both are on.
cycle_mode() {
  if [[ "$("$PROG" get-top auto-mode 2>/dev/null)" == "true" ]]; then
    echo auto
  elif [[ "$("$PROG" get-top express-mode 2>/dev/null)" == "true" ]]; then
    echo express
  else
    echo default
  fi
}

# The active feature's pinned feature-mode; empty for a feature activated
# before 1.19.0. Call only while a feature is active.
pinned_mode() {
  local m
  m="$("$PROG" get feature-mode 2>/dev/null)" || m=""
  case "$m" in
    default|auto|express) echo "$m" ;;
  esac
}

# The mode the active feature runs in: its pinned mode, else the live auto
# switch. Call only while a feature is active.
feature_mode() {
  local m
  m="$(pinned_mode)"
  if [[ -n "$m" ]]; then
    echo "$m"
  elif [[ "$("$PROG" get-top auto-mode 2>/dev/null)" == "true" ]]; then
    echo auto
  else
    echo default
  fi
}

# The mode in force now: the active feature's, or between features the cycle's.
current_mode() {
  if has_active; then
    feature_mode
  else
    cycle_mode
  fi
}

# Auto and express both count as on (1.19.0): express keeps every auto-mode
# answer unless an express rule of its own says otherwise.
auto_is_on() {
  case "$(current_mode)" in
    auto|express) return 0 ;;
    *) return 1 ;;
  esac
}

# While a feature is active: its own stage-2 pick (none = unset), else the
# planning mode pinned at activation, else brainstorming — or, for a feature
# activated before 1.19.0, the live auto-planning-mode.
feature_planning_mode() {
  local v
  v="$("$PROG" get planning-mode 2>/dev/null)" || v=""
  case "$v" in
    brainstorming|direct) echo "$v"; return 0 ;;
  esac
  v="$("$PROG" get feature-planning-mode 2>/dev/null)" || v=""
  case "$v" in
    brainstorming|direct|auto) echo "$v"; return 0 ;;
  esac
  if [[ -n "$(pinned_mode)" ]]; then
    echo brainstorming
  else
    auto_planning_mode
  fi
}

require_cycle() {
  [[ -f "$(mi_progress_file 2>/dev/null)" ]] \
    || mi_die "no active quest cycle — run /mi-run first ($1 mode is stored per cycle)"
}

# After a switch made while a feature with a pinned mode is active: the new
# cycle mode starts with the next todo item. Silent between features, and for
# a feature activated before 1.19.0, which follows the live switches.
next_item_line() {
  local a m
  a="$(active_feature)"
  [[ -n "$a" && "$a" != "null" ]] || return 0
  m="$(pinned_mode)"
  [[ -n "$m" ]] || return 0
  echo "$(cycle_mode) mode is on from the next todo item; $a finishes in $m mode. Use /mi-abort-workflow to stop it now."
}

current_stage() {
  local a
  a="$(active_feature)"
  if [[ -z "$a" || "$a" == "null" ]]; then
    echo "-"
  else
    "$PROG" get current-stage 2>/dev/null || echo "-"
  fi
}

ledger_row() {
  # ledger_row <command> <files> <artifact>
  # ledger.sh exits 0 on its "skipping append" path, so the exit code alone
  # cannot tell a dropped row from a written one — check its stderr too.
  local err
  if ! err="$("$LEDGER" append "$(current_stage)" "$1" "$2" small main "$3" 2>&1 >/dev/null)" \
     || [[ "$err" == *"skipping append"* ]]; then
    mi_info "warning: could not append ledger row ($2: $3)"
  fi
}

cmd="${1:-}"; shift || true

case "$cmd" in
  is-on)
    auto_is_on
    ;;

  answer)
    prompt="${1:?prompt required}"; answer="${2:?answer required}"; shift 2
    caller="-"
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --cmd)   [[ $# -ge 2 ]] || mi_die "answer: --cmd requires a value"; caller="$2"; shift 2 ;;
        --cmd=*) caller="${1#--cmd=}"; shift ;;
        *) mi_die "answer: unknown argument: $1" ;;
      esac
    done
    printf 'auto: %s → %s\n' "$prompt" "$answer"
    ledger_row "$caller" "auto-answer" "$prompt → $answer"
    ;;

  switch)
    mode="${1:-status}"; planning="${2:-}"
    require_cycle auto
    case "$mode" in
      on|off)
        # Only the cycle switches are written, never the active feature: a
        # feature keeps the mode pinned at its activation (next_item_line).
        if [[ "$mode" == "on" ]]; then
          case "$planning" in
            brainstorming|direct|auto) ;;
            *) mi_die "switch on: planning mode required — brainstorming, direct or auto" ;;
          esac
          "$PROG" set-top auto-mode=true express-mode=false "auto-planning-mode=$planning" >/dev/null 2>&1 \
            || mi_die "could not write auto-mode"
        else
          "$PROG" set-top auto-mode=false >/dev/null 2>&1 || mi_die "could not write auto-mode"
        fi
        if [[ "$mode" == "on" ]]; then
          ledger_row "/mi-auto" "auto-mode-switch" "auto-mode → on (planning mode: $planning)"
          echo "auto mode ON (planning mode: $planning) — remaining questions this cycle will be answered automatically"
        else
          ledger_row "/mi-auto" "auto-mode-switch" "auto-mode → off"
          echo "auto mode OFF — prompts restored"
        fi
        next_item_line
        ;;
      status)
        if [[ "$(cycle_mode)" == "auto" ]]; then
          echo "auto mode: on (planning mode: $(auto_planning_mode))"
        else
          echo "auto mode: off"
        fi
        ;;
      *) mi_die "switch: expected on|off|status, got '$mode'" ;;
    esac
    ;;

  express-switch)
    usage="usage: /mi-express [on|off]"
    [[ $# -le 1 ]] || { echo "$usage" >&2; exit 2; }
    arg="${1:-}"
    arg="${arg#"${arg%%[![:space:]]*}"}"
    arg="${arg%"${arg##*[![:space:]]}"}"
    case "$arg" in
      on|off|"") ;;
      *) echo "$usage" >&2; exit 2 ;;
    esac
    require_cycle express
    case "$arg" in
      on)
        "$PROG" set-top express-mode=true auto-mode=false >/dev/null 2>&1 \
          || mi_die "could not write express-mode"
        ledger_row "/mi-express" "express-mode-switch" "express-mode → on"
        echo "express mode ON"
        echo "Express clears at each gate only while the plugin's \`auto_clear\` setting is on (the default); with it off, each gate stops for you."
        next_item_line
        ;;
      off)
        "$PROG" set-top express-mode=false >/dev/null 2>&1 || mi_die "could not write express-mode"
        ledger_row "/mi-express" "express-mode-switch" "express-mode → off"
        echo "express mode OFF"
        next_item_line
        ;;
      *)
        if [[ "$(cycle_mode)" == "express" ]]; then
          echo "express mode: on"
        else
          echo "express mode: off"
        fi
        a="$(active_feature)"
        if [[ -n "$a" && "$a" != "null" ]]; then
          echo "$a runs in $(feature_mode) mode"
        fi
        ;;
    esac
    ;;

  mode)
    current_mode
    ;;

  planning-mode)
    # Express implements straight from the blueprint: direct, ahead of any
    # per-feature pick (1.19.0, ANS-001).
    if [[ "$(current_mode)" == "express" ]]; then
      echo direct
    elif has_active; then
      feature_planning_mode
    else
      auto_planning_mode
    fi
    ;;

  create-branch)
    slug="${1:?slug required}"; config="${2:?config.md path required}"
    [[ -f "$config" ]] || mi_die "create-branch: config not found: $config"
    grep -qE '^## GIT BRANCH[[:space:]]*$' "$config" \
      || mi_die "create-branch: no '## GIT BRANCH' heading in config.md"
    top="$(git rev-parse --show-toplevel)"
    # Exclude the data root when it lives inside the work tree: stage 2 has
    # just written blueprints/current/* there, and those must not count.
    # `/`-separated for git's pathspec (Windows' relpath uses `\`).
    rel="$(mi_py -c 'import os,sys; r=os.path.relpath(os.path.realpath(sys.argv[1]), os.path.realpath(sys.argv[2])); print("" if r.startswith("..") else r.replace(os.sep, "/"))' "$(mi_data_root)" "$top")"
    if [[ -n "$rel" && "$rel" != "." ]]; then
      dirty="$(git -C "$top" status --porcelain --untracked-files=no -- . ":(exclude)$rel")"
    else
      dirty="$(git -C "$top" status --porcelain --untracked-files=no)"
    fi
    if [[ -n "$dirty" ]]; then
      echo "auto: uncommitted changes — commit or stash, then /mi-continue"
      exit 3
    fi
    base="$(git rev-parse --abbrev-ref HEAD)"
    [[ "$base" == "HEAD" ]] && base="$(git rev-parse --short HEAD)"
    name="feat/$slug"; n=2
    while git show-ref --verify --quiet "refs/heads/$name"; do
      name="feat/$slug-$n"; n=$((n + 1))
    done
    git switch -q -c "$name"
    mi_py - "$config" "$name" <<'PYEOF'
import sys, re
path, name = sys.argv[1], sys.argv[2]
s = open(path, encoding='utf-8').read()
m = re.search(r'(?m)^## GIT BRANCH[ \t]*\n', s)
if not m:
    sys.stderr.write("error: create-branch: no '## GIT BRANCH' heading in config.md\n"); sys.exit(1)
start = m.end()
nxt = re.search(r'(?m)^## ', s[start:])
end = start + (nxt.start() if nxt else len(s) - start)
body = s[start:end]
# Keep HTML comments only; drop every other non-blank line (old candidates).
comments = re.findall(r'<!--.*?-->', body, re.DOTALL)
new_body = '\n' + ''.join(c + '\n\n' for c in comments) + name + '\n\n'
open(path, 'w', encoding='utf-8', newline='\n').write(s[:start] + new_body + s[end:])
PYEOF
    echo "auto: created branch $name from $base"
    ledger_row "/mi-plan-implementation" "auto-answer" "feature branch → $name (from $base)"
    ;;

  approve-guard)
    feature="${1:?feature required}"
    rf="$(mi_impl_dir "$feature")/inspector-review.md"
    if [[ ! -f "$rf" ]]; then
      echo "auto: review needs your look — inspector-review.md missing"
      exit 1
    fi
    # Open deferred questions also need the inspector: the stage-6 approve
    # must never close a feature while one is still unanswered.
    open_dq="$("${MI_PLUGIN_ROOT}/scripts/deferred-questions.sh" list-open "$feature" | cut -f1)"
    mi_py - "$rf" "$open_dq" <<'PYEOF'
import re, sys
content = open(sys.argv[1], encoding='utf-8').read()
open_dq = [d for d in sys.argv[2].split('\n') if d]
bad = []
for m in re.finditer(r'(?ms)^### (IR-\d{3}) —.*?(?=^### |^## |\Z)', content):
    block = m.group(0)
    scope = re.search(r'(?m)^- scope:\s*(\S+)', block)
    status = re.search(r'(?m)^- status:\s*(\S+)', block)
    if not scope or not status:
        bad.append(f"{m.group(1)} (unreadable)"); continue
    sc, st = scope.group(1), status.group(1)
    if st == 'open':
        bad.append(f"{m.group(1)} (open)")
    elif st == 'wontfix':
        bad.append(f"{m.group(1)} (wontfix)")
    elif sc not in ('fix', 're-implement'):
        bad.append(f"{m.group(1)} ({sc})")
    elif st != 'fixed':
        bad.append(f"{m.group(1)} (unreadable)")
bad += [f"{d} (open question)" for d in open_dq]
if bad:
    print("auto: review needs your look — " + ", ".join(bad))
    sys.exit(1)
PYEOF
    ;;

  *)
    echo "usage: auto.sh {is-on|answer|switch|express-switch|mode|planning-mode|create-branch|approve-guard} ..." >&2
    exit 2
    ;;
esac

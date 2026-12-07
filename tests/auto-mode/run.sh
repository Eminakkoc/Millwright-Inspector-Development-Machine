#!/usr/bin/env bash
# run.sh — tests for the auto-mode feature (AUTO-001..010).
#
# Each test prints PASS/FAIL; the suite exits 1 if any test failed.
# Tests are additive: later tasks append blocks under their own task headings.
set -uo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FIX="$REPO_ROOT/tests/auto-mode/fixtures"

pass=0
fail=0
fail_names=()

ok()   { printf "\xe2\x9c\x93 %s\n" "$1"; pass=$((pass + 1)); }
ng()   { printf "\xe2\x9c\x97 %s\n   %s\n" "$1" "$2" >&2; fail=$((fail + 1)); fail_names+=("$1"); }

SANDBOXES=()
cleanup() {
  local s
  for s in ${SANDBOXES[@]+"${SANDBOXES[@]}"}; do
    [[ -n "$s" && -d "$s" ]] && rm -rf "$s"
  done
}
trap cleanup EXIT

P="$REPO_ROOT/scripts/progress.sh"
FM="$REPO_ROOT/scripts/frontmatter.sh"
UUID1="11111111-1111-4111-8111-111111111111"

# make_sandbox [--auto] — a git repo whose data root holds one quest cycle with
# progress.md (queue: alpha beta, active null). cd's nowhere; callers run
# commands with (cd "$sb" && MI_DATA_ROOT="$sb/millwright-inspector" ...).
make_sandbox() {
  local sb dr slug
  sb="$(mktemp -d)"
  SANDBOXES+=("$sb")
  dr="$sb/millwright-inspector"
  slug="2026-09-25-demo"
  mkdir -p "$dr/quest/$slug"
  cat > "$dr/quest/active.md" <<EOF
---
slug: $slug
started: "2026-09-25"
journal-folders: [demo]
status: active
---

# Active quest pointer
EOF
  (cd "$sb" && git init -q -b main && git config user.email t@t && git config user.name t \
     && echo seed > README.md && git add README.md && git commit -qm seed)
  (cd "$sb" && MI_DATA_ROOT="$dr" "$P" init ${1:-} "$UUID1" alpha beta >/dev/null 2>&1)
  printf '%s' "$sb"
}

# run_in <sandbox> <cmd...> — run with cwd + data root set.
run_in() { local sb="$1"; shift; (cd "$sb" && MI_DATA_ROOT="$sb/millwright-inspector" "$@"); }

# assert_prompt_kept <site> <file>: fixture prompts-off/<site>.txt appears verbatim in <file>.
assert_prompt_kept() {
  local site="$1" file="$2"
  if "$REPO_ROOT/scripts/py.sh" - "$FIX/prompts-off/$site.txt" "$REPO_ROOT/$file" <<'PYEOF'; then
import sys
fx = open(sys.argv[1]).read().rstrip('\n')
body = open(sys.argv[2]).read()
sys.exit(0 if fx and fx in body else 1)
PYEOF
    ok "off: $site prompt kept verbatim in $file"
  else
    ng "off: $site prompt kept verbatim in $file" "fixture text not found (or fixture empty)"
  fi
}

# before_fixture <site> <file> <needle>...: exit 0 when the 1500 chars before
# the fixture block in <file> contain every needle.
before_fixture() {
  local site="$1" file="$2"; shift 2
  "$REPO_ROOT/scripts/py.sh" - "$FIX/prompts-off/$site.txt" "$REPO_ROOT/$file" "$@" <<'PYEOF'
import sys
fx = open(sys.argv[1]).read().rstrip('\n')
body = open(sys.argv[2]).read()
i = body.find(fx)
if i < 0: sys.exit(1)
before = body[max(0, i - 1500):i]
sys.exit(0 if all(n in before for n in sys.argv[3:]) else 1)
PYEOF
}

# assert_auto_before <site> <file> <needle>...: the 1500 chars before the fixture
# block contain '**Auto mode.**', 'auto.sh" is-on' (the quoted call) and every needle.
assert_auto_before() {
  local site="$1" file="$2"; shift 2
  if before_fixture "$site" "$file" '**Auto mode.**' 'auto.sh" is-on' "$@"; then
    ok "on: $site auto paragraph precedes prompt in $file"
  else
    ng "on: $site auto paragraph precedes prompt in $file" "missing auto paragraph or needle: $*"
  fi
}

# assert_contains <name> <file> <literal>
assert_contains() {
  if grep -qF -- "$3" "$REPO_ROOT/$2"; then ok "$1"; else ng "$1" "'$3' not in $2"; fi
}

# ---- Task 1: state -----------------------------------------------------------

t="get-top works with active null and reads missing auto-mode as null"
sb="$(make_sandbox)"
got="$(run_in "$sb" "$P" get-top auto-mode 2>&1)"
[[ "$got" == "null" ]] && ok "$t" || ng "$t" "got: $got"

t="init --auto sets auto-mode true"
sb="$(make_sandbox --auto)"
got="$(run_in "$sb" "$P" get-top auto-mode 2>&1)"
[[ "$got" == "true" ]] && ok "$t" || ng "$t" "got: $got"

t="set-top writes auto-mode with active null"
sb="$(make_sandbox)"
run_in "$sb" "$P" set-top auto-mode=true >/dev/null 2>&1
got="$(run_in "$sb" "$P" get-top auto-mode 2>&1)"
[[ "$got" == "true" ]] && ok "$t" || ng "$t" "got: $got"

for f in active queue completed id todo-list-id; do
  t="set-top refuses protected field $f"
  sb="$(make_sandbox)"
  pf="$sb/millwright-inspector/quest/2026-09-25-demo/progress.md"
  before="$(cat "$pf")"
  if run_in "$sb" "$P" set-top "$f=x" >/dev/null 2>&1; then
    ng "$t" "exit 0"
  elif [[ "$(cat "$pf")" != "$before" ]]; then
    ng "$t" "file changed"
  else
    ok "$t"
  fi
done

for f in queue completed id todo-list-id active.branch; do
  t="finish --set refuses protected field $f (shared set-top rules)"
  sb="$(make_sandbox)"
  run_in "$sb" "$P" activate >/dev/null 2>&1
  pf="$sb/millwright-inspector/quest/2026-09-25-demo/progress.md"
  before="$(cat "$pf")"
  if run_in "$sb" "$P" finish --set "$f=x" >/dev/null 2>&1; then
    ng "$t" "exit 0"
  elif [[ "$(cat "$pf")" != "$before" ]]; then
    ng "$t" "file changed"
  else
    ok "$t"
  fi
done

t="finish --set writes a typed top-level field; bare finish still works"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$P" finish --set auto-mode=true >/dev/null 2>&1
a="$(run_in "$sb" "$P" get-top auto-mode 2>/dev/null)"
run_in "$sb" "$P" activate >/dev/null 2>&1
if [[ "$a" == "true" ]] && run_in "$sb" "$P" finish >/dev/null 2>&1; then ok "$t"; else ng "$t" "auto-mode=$a"; fi

t="schema rejects non-boolean auto-mode (set-top leaves file untouched)"
sb="$(make_sandbox)"
pf="$sb/millwright-inspector/quest/2026-09-25-demo/progress.md"
before="$(cat "$pf")"
if run_in "$sb" "$P" set-top auto-mode=maybe >/dev/null 2>&1; then
  ng "$t" "exit 0"
else
  [[ "$(cat "$pf")" == "$before" ]] && ok "$t" || ng "$t" "file changed"
fi

t="legacy progress.md without new fields validates"
sb="$(make_sandbox)"
pf="$sb/millwright-inspector/quest/2026-09-25-demo/progress.md"
if run_in "$sb" "$FM" validate "$pf" progress >/dev/null 2>&1; then ok "$t"; else ng "$t" "validate failed"; fi

t="activate seeds diagram-prompt=auto when auto-mode is true"
sb="$(make_sandbox --auto)"
run_in "$sb" "$P" activate >/dev/null 2>&1
got="$(run_in "$sb" "$P" get diagram-prompt 2>&1)"
[[ "$got" == "auto" ]] && ok "$t" || ng "$t" "got: $got"

t="activate keeps diagram-prompt=prompt when auto-mode is off"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
got="$(run_in "$sb" "$P" get diagram-prompt 2>&1)"
[[ "$got" == "prompt" ]] && ok "$t" || ng "$t" "got: $got"

t="set accepts chain-finished and review-stop-shown booleans"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
if run_in "$sb" "$P" set chain-finished=true review-stop-shown=true >/dev/null 2>&1; then ok "$t"; else ng "$t" "set failed"; fi

t="reset clears chain-finished and review-stop-shown"
run_in "$sb" "$P" reset >/dev/null 2>&1
got="$(run_in "$sb" "$P" get chain-finished 2>&1)|$(run_in "$sb" "$P" get review-stop-shown 2>&1)"
[[ "$got" == "null|null" ]] && ok "$t" || ng "$t" "got: $got"

t="finish appends branch to completed-branches (deduped, null skipped)"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$P" set branch=feat/alpha >/dev/null 2>&1
run_in "$sb" "$P" finish >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$P" finish >/dev/null 2>&1          # beta: branch null → skipped
got="$(run_in "$sb" "$P" get-top 'completed-branches[]' 2>&1 | tr '\n' ',')"
[[ "$got" == "feat/alpha," ]] && ok "$t" || ng "$t" "got: $got"

# ---- Task 2: auto.sh is-on/answer/switch -----------------------------------------

A="$REPO_ROOT/scripts/auto.sh"

t="auto.sh is-on exits 1 with no quest cycle"
empty="$(mktemp -d)"; SANDBOXES+=("$empty")
if (cd "$empty" && MI_DATA_ROOT="$empty/none" "$A" is-on >/dev/null 2>&1); then ng "$t" "exit 0"; else ok "$t"; fi

t="auto.sh is-on exits 1 when field missing, 0 when true"
sb="$(make_sandbox)"
if run_in "$sb" "$A" is-on >/dev/null 2>&1; then ng "$t" "missing → on"; else
  run_in "$sb" "$P" set-top auto-mode=true >/dev/null 2>&1
  if run_in "$sb" "$A" is-on >/dev/null 2>&1; then ok "$t"; else ng "$t" "true → off"; fi
fi

t="auto.sh answer prints the audit line and a ledger row with stage '-' between features"
sb="$(make_sandbox --auto)"
out="$(run_in "$sb" "$A" answer "queue order" "accept" --cmd /mi-continue 2>/dev/null)"
ledger="$sb/millwright-inspector/quest/2026-09-25-demo/context-ledger.md"
if [[ "$out" == "auto: queue order → accept" ]] \
   && grep -qF '| - | /mi-continue | auto-answer | small | main | queue order → accept |' "$ledger"; then
  ok "$t"
else
  ng "$t" "out=$out; ledger row missing"
fi

t="auto.sh answer uses active current-stage"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" answer "planning mode" "brainstorming" --cmd /mi-plan-implementation >/dev/null 2>&1
grep -qF '| 2 | /mi-plan-implementation | auto-answer | small | main | planning mode → brainstorming |' "$ledger" \
  && ok "$t" || ng "$t" "row missing"

t="auto.sh answer warns (rc 0) when ledger.sh skips the append"
sb="$(make_sandbox --auto)"
ledger="$sb/millwright-inspector/quest/2026-09-25-demo/context-ledger.md"
mkdir -p "$ledger"
err="$(run_in "$sb" "$A" answer "queue order" "accept" --cmd /mi-continue 2>&1 >/dev/null)"; rc=$?
if [[ "$rc" == 0 && "$err" == *"could not append ledger row"* ]]; then ok "$t"; else ng "$t" "rc=$rc err=$err"; fi

t="auto.sh answer prints no warning when the ledger row is written"
sb="$(make_sandbox --auto)"
err="$(run_in "$sb" "$A" answer "queue order" "accept" --cmd /mi-continue 2>&1 >/dev/null)"
if [[ "$err" != *"could not append"* ]]; then ok "$t"; else ng "$t" "err=$err"; fi

t="auto.sh switch refuses without a quest cycle"
if (cd "$empty" && MI_DATA_ROOT="$empty/none" "$A" switch on brainstorming >/dev/null 2>&1); then ng "$t" "exit 0"; else ok "$t"; fi

t="auto.sh switch on between features sets flag + planning mode, prints ON line, logs switch row"
sb="$(make_sandbox)"
out="$(run_in "$sb" "$A" switch on direct 2>/dev/null)"
ledger="$sb/millwright-inspector/quest/2026-09-25-demo/context-ledger.md"
if [[ "$out" == "auto mode ON (planning mode: direct) — remaining questions this cycle will be answered automatically" ]] \
   && [[ "$(run_in "$sb" "$P" get-top auto-mode 2>/dev/null)" == "true" ]] \
   && [[ "$(run_in "$sb" "$P" get-top auto-planning-mode 2>/dev/null)" == "direct" ]] \
   && grep -qF '| - | /mi-auto | auto-mode-switch | small | main | auto-mode → on (planning mode: direct) |' "$ledger"; then
  ok "$t"
else
  ng "$t" "out=$out"
fi

t="auto.sh switch on auto records auto; planning-mode prints auto until the feature has its own pick"
sb="$(make_sandbox)"
run_in "$sb" "$A" switch on auto >/dev/null 2>&1
a="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$P" set planning-mode=direct >/dev/null 2>&1
b="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$a" == "auto" && "$b" == "direct" ]] && ok "$t" || ng "$t" "a=$a b=$b"

t="auto.sh switch on refuses without a planning mode, or with an unknown one, and leaves auto mode off"
sb="$(make_sandbox)"
if run_in "$sb" "$A" switch on >/dev/null 2>&1; then ng "$t" "no mode → exit 0"
elif run_in "$sb" "$A" switch on inline >/dev/null 2>&1; then ng "$t" "inline → exit 0"
elif [[ "$(run_in "$sb" "$P" get-top auto-mode 2>/dev/null)" != "null" ]]; then ng "$t" "auto-mode written"
else ok "$t"; fi

t="auto.sh switch off keeps the stored planning mode and logs a plain off row"
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
run_in "$sb" "$A" switch off >/dev/null 2>&1
ledger="$sb/millwright-inspector/quest/2026-09-25-demo/context-ledger.md"
if [[ "$(run_in "$sb" "$P" get-top auto-planning-mode 2>/dev/null)" == "direct" ]] \
   && grep -qF '| - | /mi-auto | auto-mode-switch | small | main | auto-mode → off |' "$ledger"; then
  ok "$t"
else
  ng "$t" "planning mode lost or off row missing"
fi

t="auto.sh switch status prints the planning mode when on"
run_in "$sb" "$A" switch on brainstorming >/dev/null 2>&1
out="$(run_in "$sb" "$A" switch status 2>/dev/null)"
[[ "$out" == "auto mode: on (planning mode: brainstorming)" ]] && ok "$t" || ng "$t" "got $out"

t="auto.sh planning-mode: brainstorming when nothing is stored (pre-1.14.0 cycle)"
sb="$(make_sandbox --auto)"
out="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$out" == "brainstorming" ]] && ok "$t" || ng "$t" "got $out"

t="auto.sh planning-mode: the auto-mode choice, between features and on a feature with no pick"
run_in "$sb" "$P" set-top auto-planning-mode=direct >/dev/null 2>&1
a="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
run_in "$sb" "$P" activate >/dev/null 2>&1
b="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$a|$b" == "direct|direct" ]] && ok "$t" || ng "$t" "got $a|$b"

t="auto.sh planning-mode: the feature's own stage-2 pick wins; the next feature falls back"
run_in "$sb" "$P" set planning-mode=brainstorming >/dev/null 2>&1
a="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
run_in "$sb" "$P" finish >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
b="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$a|$b" == "brainstorming|direct" ]] && ok "$t" || ng "$t" "got $a|$b"

t="schema rejects an unknown auto-planning-mode"
if run_in "$sb" "$P" set-top auto-planning-mode=inline >/dev/null 2>&1; then ng "$t" "exit 0"; else ok "$t"; fi

t="auto.sh switch on/off leaves diagram-prompt on the active feature untouched (1.19.0)"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" switch on brainstorming >/dev/null 2>&1
a="$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)"
run_in "$sb" "$A" switch off >/dev/null 2>&1
b="$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)"
[[ "$a|$b" == "prompt|prompt" ]] && ok "$t" || ng "$t" "got $a|$b"

t="auto.sh switch status prints current state"
out="$(run_in "$sb" "$A" switch status 2>/dev/null)"
[[ "$out" == "auto mode: off" ]] && ok "$t" || ng "$t" "got $out"

t="/mi-auto command exists and wraps auto.sh switch"
assert_contains "$t" commands/mi-auto.md 'auto.sh" switch'
assert_contains "/mi-auto on passes the planning mode" commands/mi-auto.md \
  'auto.sh" switch on <planning-mode>'
assert_contains "/mi-auto on asks for the planning mode when not named" commands/mi-auto.md \
  'Which planning mode should auto mode use'

# ---- Task 3: create-branch / approve-guard -------------------------------------

# cfg_file <sb> — write a config.md with an empty GIT BRANCH section; print path.
cfg_file() {
  local c="$1/millwright-inspector/workflow-stream/alpha/blueprints/current/config.md"
  mkdir -p "$(dirname "$c")"
  cat > "$c" <<'EOF'
# Config

## GIT BRANCH

<!-- one bare line -->

## Lessons learned
- path: (none yet)
EOF
  printf '%s' "$c"
}

t="create-branch ignores untracked + data-root changes, creates feat/<slug>, writes config"
sb="$(make_sandbox --auto)"
cfg="$(cfg_file "$sb")"
echo junk > "$sb/untracked.txt"
out="$(run_in "$sb" "$A" create-branch alpha "$cfg" 2>/dev/null)"; rc=$?
head_now="$(cd "$sb" && git rev-parse --abbrev-ref HEAD)"
section="$(awk '/^## GIT BRANCH/{f=1;next} /^## /{f=0} f' "$cfg" | grep -v '^[[:space:]]*$' | grep -v '^<!--')"
if [[ $rc -eq 0 && "$head_now" == "feat/alpha" && "$section" == "feat/alpha" \
      && "$out" == "auto: created branch feat/alpha from main" ]]; then
  ok "$t"
else
  ng "$t" "rc=$rc head=$head_now section=[$section] out=$out"
fi

t="create-branch appends -2 when feat/<slug> exists"
sb="$(make_sandbox --auto)"
cfg="$(cfg_file "$sb")"
(cd "$sb" && git branch feat/alpha)
run_in "$sb" "$A" create-branch alpha "$cfg" >/dev/null 2>&1
[[ "$(cd "$sb" && git rev-parse --abbrev-ref HEAD)" == "feat/alpha-2" ]] && ok "$t" || ng "$t" "not on feat/alpha-2"

t="create-branch replaces an existing candidate line in config"
sb="$(make_sandbox --auto)"
cfg="$(cfg_file "$sb")"
"$REPO_ROOT/scripts/py.sh" - "$cfg" <<'PYEOF'
import sys; p=sys.argv[1]; s=open(p).read()
open(p,'w').write(s.replace('<!-- one bare line -->\n', '<!-- one bare line -->\nfeat/old\n'))
PYEOF
run_in "$sb" "$A" create-branch alpha "$cfg" >/dev/null 2>&1
section="$(awk '/^## GIT BRANCH/{f=1;next} /^## /{f=0} f' "$cfg" | grep -v '^[[:space:]]*$' | grep -v '^<!--')"
[[ "$section" == "feat/alpha" ]] && ok "$t" || ng "$t" "section=[$section]"

t="create-branch exits 3 on a dirty tracked file and does not switch"
sb="$(make_sandbox --auto)"
cfg="$(cfg_file "$sb")"
echo changed >> "$sb/README.md"
out="$(run_in "$sb" "$A" create-branch alpha "$cfg" 2>/dev/null)"; rc=$?
if [[ $rc -eq 3 && "$out" == "auto: uncommitted changes — commit or stash, then /mi-continue" \
      && "$(cd "$sb" && git rev-parse --abbrev-ref HEAD)" == "main" ]]; then
  ok "$t"
else
  ng "$t" "rc=$rc out=$out"
fi

t="create-branch succeeds when a tracked data-root file is dirty (data root excluded)"
sb="$(make_sandbox --auto)"
cfg="$(cfg_file "$sb")"
(cd "$sb" && git add -f millwright-inspector/workflow-stream/alpha/blueprints/current/config.md \
   && git commit -qm "track config")
echo more >> "$cfg"
out="$(run_in "$sb" "$A" create-branch alpha "$cfg" 2>/dev/null)"; rc=$?
if [[ $rc -eq 0 && "$(cd "$sb" && git rev-parse --abbrev-ref HEAD)" == "feat/alpha" \
      && "$out" == "auto: created branch feat/alpha from main" ]]; then
  ok "$t"
else
  ng "$t" "rc=$rc out=$out"
fi

# review_file <sb> <blocks...>: each block "IR-001|fix|fixed"; "IR-009|-|-" = no scope/status lines.
review_file() {
  local sb="$1"; shift
  local f="$sb/millwright-inspector/workflow-stream/alpha/implementation/inspector-review.md"
  mkdir -p "$(dirname "$f")"
  { printf -- '---\nfeature: alpha\n---\n\n## Implementation Review\n\n'
    local b id sc st
    for b in "$@"; do
      IFS='|' read -r id sc st <<< "$b"
      printf '### %s — thing\n- severity: major\n' "$id"
      [[ "$sc" != "-" ]] && printf -- '- scope: %s\n' "$sc"
      [[ "$st" != "-" ]] && printf -- '- status: %s\n' "$st"
      printf -- '- details: |\n    x\n\n'
    done
  } > "$f"
}

t="approve-guard passes when every finding is fix/re-implement and fixed"
sb="$(make_sandbox)"
review_file "$sb" "IR-001|fix|fixed" "IR-002|re-implement|fixed"
out="$(run_in "$sb" "$A" approve-guard alpha 2>/dev/null)"; rc=$?
[[ $rc -eq 0 && -z "$out" ]] && ok "$t" || ng "$t" "rc=$rc out=$out"

t="approve-guard stops and names re-spec, re-plan, wontfix, open, unreadable"
review_file "$sb" "IR-001|fix|fixed" "IR-002|re-spec|fixed" "IR-003|re-plan|fixed" \
  "IR-004|fix|wontfix" "IR-005|fix|open" "IR-006|-|-"
out="$(run_in "$sb" "$A" approve-guard alpha 2>/dev/null)"; rc=$?
want="auto: review needs your look — IR-002 (re-spec), IR-003 (re-plan), IR-004 (wontfix), IR-005 (open), IR-006 (unreadable)"
[[ $rc -eq 1 && "$out" == "$want" ]] && ok "$t" || ng "$t" "rc=$rc out=$out"

t="approve-guard stops when inspector-review.md is missing"
sb="$(make_sandbox)"
out="$(run_in "$sb" "$A" approve-guard alpha 2>/dev/null)"; rc=$?
[[ $rc -eq 1 && "$out" == "auto: review needs your look — inspector-review.md missing" ]] && ok "$t" || ng "$t" "rc=$rc out=$out"

# ---- Task 4: deferred questions -----------------------------------------------

DQ="$REPO_ROOT/scripts/deferred-questions.sh"

t="deferred-questions init renders a valid file with no phantom entries"
sb="$(make_sandbox)"
f="$(run_in "$sb" "$DQ" init alpha 2>/dev/null)"
if [[ -f "$f" ]] && run_in "$sb" "$FM" validate "$f" deferred-questions >/dev/null 2>&1 \
   && [[ -z "$(run_in "$sb" "$DQ" list-open alpha 2>/dev/null)" ]]; then
  ok "$t"
else
  ng "$t" "file=$f"
fi

t="validate-on-write hook checks deferred-questions.md (valid passes, broken frontmatter blocks)"
hook_in="$(printf '{"tool_input":{"file_path":"%s"}}' "$f")"
if (cd "$sb" && printf '%s' "$hook_in" | CLAUDE_PLUGIN_ROOT="$REPO_ROOT" "$REPO_ROOT/hooks/validate-on-write.sh" >/dev/null 2>&1); then
  sed -i.bak -E 's/^id: .*/id: not-a-uuid/' "$f"
  hook_out="$(cd "$sb" && printf '%s' "$hook_in" | CLAUDE_PLUGIN_ROOT="$REPO_ROOT" "$REPO_ROOT/hooks/validate-on-write.sh" 2>/dev/null)"
  [[ "$hook_out" == *'"decision": "block"'*deferred-questions* ]] && ok "$t" || ng "$t" "broken file not blocked: $hook_out"
else
  ng "$t" "valid file rejected"
fi

t="deferred-questions add/list-open/answer/list-needs-finding/set-follow-up round-trip"
id1="$(run_in "$sb" "$DQ" add alpha "Which cache TTL?" "assumed 60s" 2>/dev/null)"
id2="$(run_in "$sb" "$DQ" add alpha $'Multi\nline?' "assumed no" 2>/dev/null)"
open1="$(run_in "$sb" "$DQ" list-open alpha 2>/dev/null)"
run_in "$sb" "$DQ" answer alpha "$id1" "use 300s" --needs-finding >/dev/null 2>&1
open2="$(run_in "$sb" "$DQ" list-open alpha 2>/dev/null)"
nf1="$(run_in "$sb" "$DQ" list-needs-finding alpha 2>/dev/null)"
run_in "$sb" "$DQ" set-follow-up alpha "$id1" IR-007 >/dev/null 2>&1
nf2="$(run_in "$sb" "$DQ" list-needs-finding alpha 2>/dev/null)"
if [[ "$id1" == "DQ-001" && "$id2" == "DQ-002" \
      && "$open1" == $'DQ-001\tWhich cache TTL?\nDQ-002\tMulti line?' \
      && "$open2" == $'DQ-002\tMulti line?' \
      && "$nf1" == $'DQ-001\tWhich cache TTL?\tuse 300s' \
      && -z "$nf2" ]]; then
  ok "$t"
else
  ng "$t" "id1=$id1 id2=$id2 open1=[$open1] open2=[$open2] nf1=[$nf1] nf2=[$nf2]"
fi

t="deferred-questions list-open with no file prints nothing and exits 0"
sb="$(make_sandbox)"
out="$(run_in "$sb" "$DQ" list-open alpha 2>/dev/null)"; rc=$?
[[ $rc -eq 0 && -z "$out" ]] && ok "$t" || ng "$t" "rc=$rc out=$out"

t="deferred-questions path prints exactly one line with no trailing blank line"
sb="$(make_sandbox)"
outfile="$(mktemp)"; expectfile="$(mktemp)"
run_in "$sb" "$DQ" path alpha >"$outfile" 2>/dev/null
printf '%s\n' "$sb/millwright-inspector/workflow-stream/alpha/implementation/deferred-questions.md" >"$expectfile"
lines="$(wc -l < "$outfile" | tr -d ' ')"
if [[ "$lines" == "1" ]] && diff -q "$outfile" "$expectfile" >/dev/null 2>&1; then
  ok "$t"
else
  ng "$t" "lines=$lines content=[$(cat "$outfile")]"
fi
rm -f "$outfile" "$expectfile"

# ---- Task 6: stage 1.5–2 sites -------------------------------------------------
assert_prompt_kept queue-order commands/mi-continue.md
# 1.19.0 (SAP-003): item 5 checks auto.sh mode, so express accepts the order too.
t="on: queue-order auto/express paragraph (auto.sh mode) precedes prompt in commands/mi-continue.md"
if before_fixture queue-order commands/mi-continue.md '**Auto and express mode.**' \
     'auto.sh" mode' '"queue order" "accept"'; then ok "$t"; else ng "$t" "missing paragraph or needle"; fi
assert_prompt_kept draw-skipped commands/mi-draw-diagrams.md
assert_auto_before draw-skipped commands/mi-draw-diagrams.md '"generate skipped diagrams" "y"'
assert_contains "item 7 Stop continues into Step 2B only on a later auto/express batch" commands/mi-continue.md \
  'Do NOT auto-fire Step 2B from here — except on a later batch in auto or express mode (`auto.sh mode` printed `auto` or `express` at item 5): there, continue straight into Step 2B without re-prompting (item 5 above already recorded'
assert_contains "mi-run parses --auto" commands/mi-run.md '--auto'
assert_contains "mi-run turns auto mode on right after init" commands/mi-run.md 'auto.sh" switch on <planning-mode>'
assert_contains "mi-run asks for the planning mode when --auto names none" commands/mi-run.md \
  'Which planning mode should auto mode use'
assert_contains "mi-run accepts --auto=<mode>" commands/mi-run.md '`--auto=brainstorming`, `--auto=direct` or `--auto=auto`'
assert_contains "stage-2 stop names the planning mode in auto mode" commands/mi-apply-impact.md \
  'auto.sh" planning-mode'
assert_contains "stage-2 hand-off carries the planning note" commands/mi-apply-impact.md '${planning_note}'
assert_contains "stage-2 reply saves the feature's planning mode" commands/mi-apply-impact.md \
  'progress.sh" set "planning-mode=<mode>"'
assert_contains "mi-apply-impact logs the blueprint-diagrams auto answer" commands/mi-apply-impact.md \
  'auto.sh" answer "blueprint diagrams" "auto" --cmd /mi-apply-impact'
assert_contains "Step B skips pre-fill for completed branches" docs/blueprint-regeneration.md \
  "completed-branches[]"

# ---- Task 7: stage 3 -----------------------------------------------------------
assert_prompt_kept branch-empty commands/mi-plan-implementation.md
assert_auto_before branch-empty commands/mi-plan-implementation.md 'auto.sh" create-branch' 'exit 3'
assert_prompt_kept planning-mode commands/mi-plan-implementation.md
assert_auto_before planning-mode commands/mi-plan-implementation.md \
  'auto.sh" planning-mode' '"planning mode" "<mode>"'
assert_contains "direct mode follows the chain rules in auto mode" commands/mi-plan-implementation.md \
  'Its finishing rule does not apply — direct mode has no finishing step.'
assert_contains "direct-mode caveat becomes a warning in auto mode" commands/mi-plan-implementation.md \
  'auto: warning — <reason>; direct mode skips the design/plan gates'
assert_prompt_kept primer-4a commands/mi-plan-implementation.md

RULES=templates/auto-mode-chain-rules.md
for needle in 'deferred-questions.sh" add' 'Do not create a git worktree' \
  'one item per reply' 'auto: open point <X> unresolved — answer, then /mi-continue' \
  'option 3' 'progress.sh" set chain-finished=true' '/mi-continue'; do
  assert_contains "chain rules mention: $needle" "$RULES" "$needle"
done

t="chain rules are referenced, never inlined, by /mi-implement and the 4a primer"
ref='$CLAUDE_PLUGIN_ROOT/templates/auto-mode-chain-rules.md'
marker='one item per reply'
if grep -qF "$ref" "$REPO_ROOT/commands/mi-implement.md" \
   && grep -qF "$ref" "$REPO_ROOT/commands/mi-plan-implementation.md" \
   && ! grep -qF "$marker" "$REPO_ROOT/commands/mi-implement.md" \
   && ! grep -qF "$marker" "$REPO_ROOT/commands/mi-plan-implementation.md"; then
  ok "$t"
else
  ng "$t" "reference missing or rules text inlined"
fi

assert_contains "/mi-implement counts as design approval" commands/mi-implement.md 'counts as design approval'
assert_contains "/mi-implement: plan without inspector review" commands/mi-implement.md 'without waiting for an inspector review'

# ---- Task 8: Resume Handler ------------------------------------------------------
MC=commands/mi-continue.md
assert_prompt_kept chain-complete $MC
assert_auto_before chain-complete $MC 'chain-finished' '"chain completion" "completed"'
assert_prompt_kept drift $MC
assert_auto_before drift $MC '"drift check" "auto"'
assert_prompt_kept manual-test-offer $MC
assert_auto_before manual-test-offer $MC '"manual test plan" "y"'
assert_prompt_kept manual-test-offer-skipped $MC
assert_auto_before manual-test-offer-skipped $MC '"manual test plan" "y"'
assert_contains "Resume Step 2 records subagent-driven in auto mode" $MC \
  'auto.sh" answer "execution mode" "subagent-driven" --cmd /mi-continue'
assert_contains "Resume Step 6 converts needs-finding deferred questions" $MC \
  'deferred-questions.sh" list-needs-finding'

t="Resume Step 6 DQ conversion snippet is idempotent (behaviour)"
sb="$(make_sandbox)"
run_in "$sb" "$DQ" add alpha "TTL?" "60s" >/dev/null 2>&1
run_in "$sb" "$DQ" answer alpha DQ-001 "300s" --needs-finding >/dev/null 2>&1
rf="$sb/millwright-inspector/workflow-stream/alpha/implementation/inspector-review.md"
printf -- '---\nfeature: alpha\n---\n\n## Implementation Review\n\n' > "$rf"
snippet="$("$REPO_ROOT/scripts/py.sh" - "$REPO_ROOT/$MC" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
m = re.search(r'```bash\n(# Deferred questions → findings.*?)```', s, re.S)
print(m.group(1) if m else '')
PYEOF
)"
if [[ -z "$snippet" ]]; then
  ng "$t" "snippet starting '# Deferred questions → findings' not found"
else
  for _ in 1 2; do
    run_in "$sb" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" active_feature=alpha bash -c "$snippet" >/dev/null 2>&1
  done
  n="$(grep -c '^### IR-' "$rf")"
  fu="$(grep -E '^- follow-up:' "$sb/millwright-inspector/workflow-stream/alpha/implementation/deferred-questions.md")"
  [[ "$n" == "1" && "$fu" == "- follow-up: IR-001" ]] && ok "$t" || ng "$t" "n=$n fu=$fu"
fi

# ---- Task 9: manual tests + review stop -------------------------------------------
assert_prompt_kept mt-run-offer commands/mi-manual-test-plan.md
assert_auto_before mt-run-offer commands/mi-manual-test-plan.md '"run manual test" "y-autonomous"'
assert_prompt_kept mt-seed commands/mi-manual-test-run.md
assert_auto_before mt-seed commands/mi-manual-test-run.md '"auto-seed failures" "y"'
assert_prompt_kept mt-closed-ir commands/mi-manual-test-run.md
assert_auto_before mt-closed-ir commands/mi-manual-test-run.md '"seed <IR-NNN>" "a"' 'reopen the IR'
assert_prompt_kept mt-orphan commands/mi-manual-test-run.md
assert_auto_before mt-orphan commands/mi-manual-test-run.md '"seed <scenario id>" "a"' 'seed into the existing regression family'
assert_prompt_kept mt-guided-rerun commands/mi-manual-test-run.md
assert_auto_before mt-guided-rerun commands/mi-manual-test-run.md '"guided re-run" "n"'
assert_prompt_kept mt-handoff commands/mi-manual-test-run.md
assert_auto_before mt-handoff commands/mi-manual-test-run.md \
  'auto: review stop for <feature> — check commits <base>..HEAD, diagrams and test results; add findings to inspector-review.md or leave it empty, then /mi-continue (No findings → it approves and completes.)' \
  'review-stop-shown=true'
assert_contains "Inspector Handler fires the review stop once" $MC 'progress.sh" get review-stop-shown'
assert_contains "Inspector Handler review stop line" $MC \
  'auto: review stop for <feature> — check commits <base>..HEAD, diagrams and test results; add findings to inspector-review.md or leave it empty, then /mi-continue (No findings → it approves and completes.)'
assert_prompt_kept inspector-3a $MC
assert_auto_before inspector-3a $MC 'deferred-questions.sh" list-open' '"no findings, complete" "y"'

# ---- Task 10: review + approval ----------------------------------------------------
MR=commands/mi-review.md
assert_prompt_kept review-mode $MR
assert_auto_before review-mode $MR '"review mode" "direct"'
assert_prompt_kept review-3a-approve $MR
assert_auto_before review-3a-approve $MR 'auto.sh" approve-guard' '"review approve" "approve"'
assert_prompt_kept review-3b-approve $MR
assert_auto_before review-3b-approve $MR 'auto.sh" approve-guard' '"review approve" "approve"'
assert_contains "direct-mode caveat becomes a warning in auto mode" $MR \
  'auto: warning — <IR-NNN> is <scope>; direct mode may skip the design/plan gates it needs'
assert_contains "mi-review header allows the guarded auto hand-off" $MR \
  'unless auto mode is on and `auto.sh approve-guard` passes'
assert_prompt_kept rr-confirm $MC
assert_auto_before rr-confirm $MC '"all findings resolved, complete" "y"'
assert_prompt_kept rr-stale $MC
assert_auto_before rr-stale $MC '"refresh diagrams" "y"'
assert_prompt_kept rr-skipped $MC
assert_auto_before rr-skipped $MC '"generate skipped diagrams" "y"'
assert_contains "Inspector Step 3b rule loosened" $MC \
  'Do not auto-fire `/mi-complete-workflow` — unless auto mode is on and `auto.sh approve-guard` passes'

# ---- Task 11: clear gates + stacked note ----------------------------------------------
assert_prompt_kept gate-2-3 $MC
assert_auto_before gate-2-3 $MC 'auto: clear gate stage-2-to-3 — type /clear, then /mi-continue'
assert_prompt_kept gate-5-6 $MR
assert_auto_before gate-5-6 $MR 'auto: clear gate stage-5-to-6 — type /clear, then /mi-continue'
assert_prompt_kept gate-8-2 commands/mi-complete-workflow.md
assert_auto_before gate-8-2 commands/mi-complete-workflow.md 'auto: clear gate stage-8-to-2 — type /clear, then /mi-continue'

t="stacked-branch note prints only for an unmerged previous branch under this base"
snippet="$("$REPO_ROOT/scripts/py.sh" - "$REPO_ROOT/commands/mi-complete-workflow.md" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
m = re.search(r'```bash\n(?:(?!```).)*?(# Stacked-branch note.*?)```', s, re.S)
print(m.group(1) if m else '')
PYEOF
)"
if [[ -z "$snippet" ]]; then
  ng "$t" "snippet '# Stacked-branch note' not found"
else
  sb="$(make_sandbox)"
  (cd "$sb" && git switch -qc feat/alpha && echo a > a && git add a && git commit -qm a \
     && git switch -qc feat/beta && echo b > b && git add b && git commit -qm b)
  base_b="$(cd "$sb" && git rev-parse feat/alpha)"
  run_in "$sb" "$P" set-top 'completed-branches=["feat/alpha","feat/beta"]' >/dev/null 2>&1
  out1="$(run_in "$sb" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" finished_branch=feat/beta finished_base="$base_b" bash -c "$snippet" 2>/dev/null)"
  (cd "$sb" && git switch -q main && git merge -q --ff-only feat/alpha)
  out2="$(run_in "$sb" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" finished_branch=feat/beta finished_base="$base_b" bash -c "$snippet" 2>/dev/null)"
  if [[ "$out1" == "stacked: feat/beta is based on feat/alpha (unmerged)" && -z "$out2" ]]; then
    ok "$t"
  else
    ng "$t" "out1=[$out1] out2=[$out2]"
  fi
fi

t="stacked note shares one continuous bash fence with the finished_branch/finished_base capture and the finish call (no re-query after finish)"
check="$("$REPO_ROOT/scripts/py.sh" - "$REPO_ROOT/commands/mi-complete-workflow.md" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
result = "missing"
for fence in re.findall(r'```bash\n(.*?)```', s, re.S):
    if '# Stacked-branch note' in fence:
        before = fence[:fence.index('# Stacked-branch note')]
        needles = ['finished_branch=', 'finished_base=', 'progress.sh" finish']
        result = "yes" if all(n in before for n in needles) else "no"
        break
print(result)
PYEOF
)"
[[ "$check" == "yes" ]] && ok "$t" || ng "$t" "check=$check"

t="stacked note still prints on a Branch I resume (pair recovered from archived primer)"
fence="$("$REPO_ROOT/scripts/py.sh" - "$REPO_ROOT/commands/mi-complete-workflow.md" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
for fence in re.findall(r'```bash\n(.*?)```', s, re.S):
    if '# Stacked-branch note' in fence:
        print(fence); break
PYEOF
)"
sb="$(make_sandbox)"
(cd "$sb" && git switch -qc feat/alpha && echo a > a && git add a && git commit -qm a \
   && git switch -qc feat/beta && echo b > b && git add b && git commit -qm b)
base_b="$(cd "$sb" && git rev-parse feat/alpha)"
run_in "$sb" "$P" set-top 'completed-branches=["feat/alpha","feat/beta"]' >/dev/null 2>&1
dr="$sb/millwright-inspector"
mkdir -p "$dr/workflow-stream/beta/blueprints/history/v1"
printf -- '---\nid: x\n---\n\n## Active scope\n\n- branch: feat/beta\n- base-commit: %s\n' "$base_b" \
  > "$dr/workflow-stream/beta/blueprints/history/v1/primer.md"
out="$(run_in "$sb" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" data_root="$dr" active_feature=beta branch_route=I \
       bash -c "latest_finalized_version() { echo 1; }; $fence" 2>/dev/null)"
[[ "$out" == "stacked: feat/beta is based on feat/alpha (unmerged)" ]] && ok "$t" || ng "$t" "out=[$out]"

# ---- Task 12: never-auto audit --------------------------------------------------------
t="never-auto rules match the audited list"
cur="$(cd "$REPO_ROOT" && grep -rniE 'never auto|do not auto|Do NOT auto-fire|Wait for the' commands docs \
       | grep -v '^docs/superpowers/' | sed -E 's/:[0-9]+:/:/' | LC_ALL=C sort)"
if [[ "$cur" == "$(cat "$FIX/never-auto-expected.txt")" ]]; then ok "$t"; else
  ng "$t" "diff: $(diff <(printf '%s\n' "$cur") "$FIX/never-auto-expected.txt" | head -5)"
fi

assert_contains "CHANGELOG has the 1.9.0 Auto mode entry" CHANGELOG.md '## 1.9.0 — Auto mode'
assert_contains "README has an Auto mode section" README.md '## Auto mode'
assert_contains "project doc lists /mi-auto" docs/millwright-inspector-project.md '/mi-auto'
assert_contains "project doc lists /mi-implement" docs/millwright-inspector-project.md '/mi-implement'

# ---- Final fixes ---------------------------------------------------------------

# Item 1: Review-Resume Step 1 only auto-answers "y" after a passing approve-guard.
assert_auto_before rr-confirm $MC 'auto.sh" approve-guard'

# Item 2: create-branch verifies the '## GIT BRANCH' heading BEFORE switching branches.
t="create-branch exits 1 (not 3) when config.md has no GIT BRANCH heading; HEAD and branches unchanged"
sb="$(make_sandbox --auto)"
cfg="$sb/millwright-inspector/workflow-stream/alpha/blueprints/current/config.md"
mkdir -p "$(dirname "$cfg")"
cat > "$cfg" <<'EOF'
# Config

## Lessons learned
- path: (none yet)
EOF
before_branches="$(cd "$sb" && git branch --format='%(refname:short)' | sort)"
out="$(run_in "$sb" "$A" create-branch alpha "$cfg" 2>&1)"; rc=$?
head_now="$(cd "$sb" && git rev-parse --abbrev-ref HEAD)"
after_branches="$(cd "$sb" && git branch --format='%(refname:short)' | sort)"
if [[ $rc -eq 1 && "$head_now" == "main" && "$before_branches" == "$after_branches" \
      && "$out" == *"GIT BRANCH"* ]]; then
  ok "$t"
else
  ng "$t" "rc=$rc head=$head_now before=[$before_branches] after=[$after_branches] out=$out"
fi

assert_contains "mi-plan-implementation relays non-3 create-branch exits and stops" commands/mi-plan-implementation.md \
  'On any other non-zero exit, relay the error and stop.'

# Item 3: /mi-auto's fence no longer reads an unassigned $mode.
assert_contains "mi-auto.md assigns mode inside the fence" commands/mi-auto.md 'mode="$ARGUMENTS"'

# Item 4: orphan-family / closed-IR auto answers name the concrete reopen/seed option
# (needles updated above at the mt-closed-ir / mt-orphan assert_auto_before calls).

# Item 6: CHANGELOG/README no longer claim every unresolved deferred question becomes a finding.
assert_contains "CHANGELOG deferred-questions wording: needs-finding conversion" CHANGELOG.md \
  'answered entries marked `needs-finding` become'
assert_contains "README deferred-questions wording: needs-finding conversion" README.md \
  'Answered entries marked `needs-finding` become findings automatically'

# Item 7: Inspector Step 0.5 prints an 'Open deferred questions:' header only when rows exist.
t="Step 0.5 prints 'Open deferred questions:' header only when open DQ rows exist"
snippet="$("$REPO_ROOT/scripts/py.sh" - "$REPO_ROOT/$MC" <<'PYEOF'
import re, sys
s = open(sys.argv[1]).read()
m = re.search(r'```bash\n(if "\$CLAUDE_PLUGIN_ROOT/scripts/auto\.sh" is-on.*?)```', s, re.S)
print(m.group(1) if m else '')
PYEOF
)"
if [[ -z "$snippet" ]]; then
  ng "$t" "Inspector Step 0.5 snippet not found"
else
  sb1="$(make_sandbox --auto)"; run_in "$sb1" "$P" activate >/dev/null 2>&1
  out_no_dq="$(run_in "$sb1" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" active_feature=alpha bash -c "$snippet" 2>&1)"

  sb2="$(make_sandbox --auto)"; run_in "$sb2" "$P" activate >/dev/null 2>&1
  run_in "$sb2" "$DQ" add alpha "TTL?" "60s" >/dev/null 2>&1
  out_with_dq="$(run_in "$sb2" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" active_feature=alpha bash -c "$snippet" 2>&1)"

  if [[ "$out_no_dq" != *"Open deferred questions:"* \
        && "$out_with_dq" == *"Open deferred questions:"* \
        && "$out_with_dq" == *"TTL?"* ]]; then
    ok "$t"
  else
    ng "$t" "no_dq=[$out_no_dq] with_dq=[$out_with_dq]"
  fi
fi

# Item 8: mi-run's usage/error string mentions --auto.
assert_contains "mi-run usage/error string lists --auto and --express" commands/mi-run.md \
  '/mi-run <folder1> [<folder2> ...] [--archive-active] [--auto[=brainstorming|direct|auto]] [--express]'

# Item 9: spec §3 rows 15 and 20 carry the concrete auto behaviour, not a placeholder.
SPEC=docs/superpowers/specs/2026-09-25-auto-mode-design.md
assert_contains "spec row 15 names the concrete reopen/seed answer" $SPEC \
  'Answer `a` (reopen the closed IR / seed into the regression family — keeps the failure open)'
assert_contains "spec row 20 requires a passing approve-guard" $SPEC \
  'Answer `y` only when `approve-guard` passes; otherwise print its line and show the prompt'

# ---- Follow-up: approve-guard stops on open deferred questions -----------------

t="approve-guard stops and names open deferred questions even when every finding is fixed"
sb="$(make_sandbox)"
review_file "$sb" "IR-001|fix|fixed"
run_in "$sb" "$DQ" add alpha "Which TTL?" "60s" >/dev/null 2>&1
run_in "$sb" "$DQ" add alpha "Retry count?" "3" >/dev/null 2>&1
run_in "$sb" "$DQ" answer alpha DQ-002 "3 is fine" >/dev/null 2>&1
out="$(run_in "$sb" "$A" approve-guard alpha 2>/dev/null)"; rc=$?
want="auto: review needs your look — DQ-001 (open question)"
[[ $rc -eq 1 && "$out" == "$want" ]] && ok "$t" || ng "$t" "rc=$rc out=$out"

t="approve-guard lists findings before open deferred questions in one line"
review_file "$sb" "IR-001|fix|fixed" "IR-002|re-spec|fixed"
out="$(run_in "$sb" "$A" approve-guard alpha 2>/dev/null)"; rc=$?
want="auto: review needs your look — IR-002 (re-spec), DQ-001 (open question)"
[[ $rc -eq 1 && "$out" == "$want" ]] && ok "$t" || ng "$t" "rc=$rc out=$out"

t="approve-guard passes once every deferred question is answered"
run_in "$sb" "$DQ" answer alpha DQ-001 "60s" >/dev/null 2>&1
review_file "$sb" "IR-001|fix|fixed"
out="$(run_in "$sb" "$A" approve-guard alpha 2>/dev/null)"; rc=$?
[[ $rc -eq 0 && -z "$out" ]] && ok "$t" || ng "$t" "rc=$rc out=$out"

t="Inspector Step 0 counts every seeded failure once"
# Runs the awk program exactly as written in the command. Case A: two seeded
# failures in separate blocks (the old program counted only the last block).
# Case B: one seeded failure followed by a ## section (the old program
# counted it twice).
prog="$(python3 - "$REPO_ROOT/commands/mi-continue.md" <<'PYEOF2'
import re, sys
s = open(sys.argv[1]).read()
m = re.search(r"seeded_failed=\"\$\(awk -v f=3 '(.*?)' \"\$results_path\"\)\"", s, re.S)
print(m.group(1) if m else '')
PYEOF2
)"
res_a="$(mktemp)"; res_b="$(mktemp)"; SANDBOXES+=("$res_a" "$res_b")
cat > "$res_a" <<'EOF'
### S-01 — first
- **Verdict:** fail
- **Seeded:** true

### S-02 — second
- **Verdict:** fail
- **Seeded:** false   ← not seeded

### S-03 — third
- **Verdict:** fail
- **Seeded:** true
EOF
cat > "$res_b" <<'EOF'
### S-01 — first
- **Verdict:** fail
- **Seeded:** true

## Notes
EOF
a="$(awk -v f=3 "$prog" "$res_a" 2>&1)"
b="$(awk -v f=3 "$prog" "$res_b" 2>&1)"
[[ -n "$prog" && "$a|$b" == "2|1" ]] && ok "$t" || ng "$t" "got [$a|$b]"

# fence_after <file> <marker>: print the first ```bash fence after <marker>.
fence_after() {
  python3 - "$REPO_ROOT/$1" "$2" <<'PYEOF2'
import re, sys
s = open(sys.argv[1]).read()
i = s.find(sys.argv[2])
m = re.compile(r'```bash\n(.*?)```', re.S).search(s, i) if i >= 0 else None
if not m:
    sys.exit(1)
print(m.group(1), end='')
PYEOF2
}

# The manual-test-plan change-summary gate names the cause of a refusal. It
# used to read $? inside `if ! cmd; then`, which is always 0, so every refusal
# said "exited 0". Runs the fence as written against a stub commits.sh.
gate="$(fence_after commands/mi-manual-test-plan.md '**Change-summary freshness gate.**')"
gate_root="$(mktemp -d)"; SANDBOXES+=("$gate_root")
mkdir -p "$gate_root/scripts"
printf '#!/usr/bin/env bash\nexit "$GATE_RC"\n' > "$gate_root/scripts/commits.sh"
chmod +x "$gate_root/scripts/commits.sh"
for sh in bash zsh; do
  command -v "$sh" >/dev/null 2>&1 || continue
  for want in "1:is stale" "2:is missing" "0:"; do
    rc_in="${want%%:*}"; text="${want#*:}"
    t="mi-manual-test-plan change-summary gate ($sh): change-summary-fresh exit $rc_in"
    out="$(CLAUDE_PLUGIN_ROOT="$gate_root" GATE_RC="$rc_in" active_feature=alpha "$sh" -c "$gate" 2>&1)"; rc_out=$?
    if [[ "$rc_in" == 0 ]]; then
      [[ -n "$gate" && $rc_out -eq 0 && -z "$out" ]] && ok "$t" || ng "$t" "rc=$rc_out out=$out"
    else
      [[ -n "$gate" && $rc_out -eq 1 && "$out" == *"$text"* ]] && ok "$t" || ng "$t" "rc=$rc_out out=$out"
    fi
  done
done

# ---- Express mode selection (1.19.0, SEL-001..005) ----------------------------

PF_REL="millwright-inspector/quest/2026-09-25-demo/progress.md"

# What express-switch on prints: the ON line, then the auto_clear note (1.19.0, ANS-007).
EXPRESS_ON="express mode ON
Express clears at each gate only while the plugin's \`auto_clear\` setting is on (the default); with it off, each gate stops for you."

# strip_pins <sb> — make the active record look like one activated before
# 1.19.0: no feature-mode, no feature-planning-mode.
strip_pins() {
  python3 - "$1/$PF_REL" <<'PYEOF'
import re, sys, yaml
p = sys.argv[1]
s = open(p).read()
m = re.match(r'^---\n(.*?)\n---\n(.*)$', s, re.DOTALL)
fm = yaml.safe_load(m.group(1))
fm['active'].pop('feature-mode', None)
fm['active'].pop('feature-planning-mode', None)
open(p, 'w').write('---\n' + yaml.safe_dump(fm, default_flow_style=False, sort_keys=False) + '---\n' + m.group(2))
PYEOF
}

# SEL-001
t="set-top writes express-mode; a cycle without it reads null"
sb="$(make_sandbox)"
a="$(run_in "$sb" "$P" get-top express-mode 2>&1)"
run_in "$sb" "$P" set-top express-mode=true >/dev/null 2>&1
b="$(run_in "$sb" "$P" get-top express-mode 2>&1)"
[[ "$a|$b" == "null|true" ]] && ok "$t" || ng "$t" "got $a|$b"

t="schema rejects non-boolean express-mode (set-top leaves file untouched)"
before="$(cat "$sb/$PF_REL")"
if run_in "$sb" "$P" set-top express-mode=maybe >/dev/null 2>&1; then ng "$t" "exit 0"
elif [[ "$(cat "$sb/$PF_REL")" != "$before" ]]; then ng "$t" "file changed"
else ok "$t"; fi

t="activate pins feature-mode: default, express, auto, and auto when both switches are on"
got=""
for sets in "auto-mode=false" "express-mode=true" "auto-mode=true" "auto-mode=true express-mode=true"; do
  sb="$(make_sandbox)"
  # shellcheck disable=SC2086
  run_in "$sb" "$P" set-top $sets >/dev/null 2>&1
  run_in "$sb" "$P" activate >/dev/null 2>&1
  got="$got$(run_in "$sb" "$P" get feature-mode 2>&1),"
done
[[ "$got" == "default,express,auto,auto," ]] && ok "$t" || ng "$t" "got $got"

t="activate copies auto-planning-mode as feature-planning-mode only when it is set"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
a="$(run_in "$sb" "$P" get feature-planning-mode 2>&1)"
run_in "$sb" "$P" finish >/dev/null 2>&1
run_in "$sb" "$P" set-top auto-planning-mode=direct >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
b="$(run_in "$sb" "$P" get feature-planning-mode 2>&1)"
[[ "$a|$b" == "null|direct" ]] && ok "$t" || ng "$t" "got $a|$b"

t="an active record without feature-mode still validates"
sb="$(make_sandbox --auto)"
run_in "$sb" "$P" activate >/dev/null 2>&1
strip_pins "$sb"
if run_in "$sb" "$FM" validate "$sb/$PF_REL" progress >/dev/null 2>&1; then ok "$t"; else ng "$t" "validate failed"; fi

# SEL-002
t="the two switches never leave both modes on"
sb="$(make_sandbox)"
bad=""
for step in "switch on direct" "express-switch on" "switch on auto" "express-switch off" \
            "express-switch on" "switch off" "switch on brainstorming" "express-switch off"; do
  # shellcheck disable=SC2086
  run_in "$sb" "$A" $step >/dev/null 2>&1
  am="$(run_in "$sb" "$P" get-top auto-mode 2>/dev/null)"
  em="$(run_in "$sb" "$P" get-top express-mode 2>/dev/null)"
  [[ "$am" == "true" && "$em" == "true" ]] && bad="$bad [$step]"
done
[[ -z "$bad" ]] && ok "$t" || ng "$t" "both on after:$bad"

t="express on turns auto off; auto on turns express off; each off leaves the other alone"
sb="$(make_sandbox)"
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
s1="$(run_in "$sb" "$P" get-top auto-mode 2>/dev/null)/$(run_in "$sb" "$P" get-top express-mode 2>/dev/null)"
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
s2="$(run_in "$sb" "$P" get-top auto-mode 2>/dev/null)/$(run_in "$sb" "$P" get-top express-mode 2>/dev/null)"
run_in "$sb" "$A" express-switch off >/dev/null 2>&1
s3="$(run_in "$sb" "$P" get-top auto-mode 2>/dev/null)/$(run_in "$sb" "$P" get-top express-mode 2>/dev/null)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
run_in "$sb" "$A" switch off >/dev/null 2>&1
s4="$(run_in "$sb" "$P" get-top auto-mode 2>/dev/null)/$(run_in "$sb" "$P" get-top express-mode 2>/dev/null)"
[[ "$s1|$s2|$s3|$s4" == "false/true|true/false|true/false|false/true" ]] && ok "$t" || ng "$t" "got $s1|$s2|$s3|$s4"

t="express off after express on leaves default mode (is-on off, status off)"
sb="$(make_sandbox)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
run_in "$sb" "$A" express-switch off >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
fm_="$(run_in "$sb" "$P" get feature-mode 2>/dev/null)"
if run_in "$sb" "$A" is-on >/dev/null 2>&1; then ng "$t" "is-on exit 0"
else [[ "$fm_" == "default" ]] && ok "$t" || ng "$t" "feature-mode=$fm_"; fi

# SEL-003
LEDGER_REL="millwright-inspector/quest/2026-09-25-demo/context-ledger.md"

t="express-switch on/off between features prints ON/OFF and logs express-mode-switch rows"
sb="$(make_sandbox)"
on_out="$(run_in "$sb" "$A" express-switch on 2>/dev/null)"
off_out="$(run_in "$sb" "$A" express-switch off 2>/dev/null)"
if [[ "$on_out" == "$EXPRESS_ON" && "$off_out" == "express mode OFF" ]] \
   && grep -qF '| - | /mi-express | express-mode-switch | small | main | express-mode → on |' "$sb/$LEDGER_REL" \
   && grep -qF '| - | /mi-express | express-mode-switch | small | main | express-mode → off |' "$sb/$LEDGER_REL"; then
  ok "$t"
else
  ng "$t" "on=[$on_out] off=[$off_out]"
fi

t="express-switch with no argument prints the state; with a feature active, also its mode"
sb="$(make_sandbox)"
a="$(run_in "$sb" "$A" express-switch "" 2>/dev/null)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
b="$(run_in "$sb" "$A" express-switch 2>/dev/null)"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" express-switch off >/dev/null 2>&1
c="$(run_in "$sb" "$A" express-switch 2>/dev/null | tr '\n' '|')"
[[ "$a" == "express mode: off" && "$b" == "express mode: on" \
   && "$c" == "express mode: off|alpha runs in express mode|" ]] && ok "$t" || ng "$t" "a=[$a] b=[$b] c=[$c]"

t="express-switch accepts a padded argument"
sb="$(make_sandbox)"
out="$(run_in "$sb" "$A" express-switch "  on  " 2>/dev/null)"
[[ "$out" == "$EXPRESS_ON" && "$(run_in "$sb" "$P" get-top express-mode 2>/dev/null)" == "true" ]] \
  && ok "$t" || ng "$t" "out=[$out]"

for bad_arg in "on now" "On" "yes" "status"; do
  t="express-switch '$bad_arg' prints the usage line and changes nothing"
  sb="$(make_sandbox)"
  before="$(cat "$sb/$PF_REL")"
  err="$(run_in "$sb" "$A" express-switch "$bad_arg" 2>&1 >/dev/null)"; rc=$?
  if [[ $rc -ne 0 && "$err" == "usage: /mi-express [on|off]" && "$(cat "$sb/$PF_REL")" == "$before" \
        && ! -e "$sb/$LEDGER_REL" ]]; then
    ok "$t"
  else
    ng "$t" "rc=$rc err=[$err]"
  fi
done

t="express-switch with two arguments prints the usage line"
sb="$(make_sandbox)"
err="$(run_in "$sb" "$A" express-switch on now 2>&1 >/dev/null)"; rc=$?
[[ $rc -ne 0 && "$err" == "usage: /mi-express [on|off]" ]] && ok "$t" || ng "$t" "rc=$rc err=[$err]"

t="express-switch refuses without a quest cycle, with the auto switch's message"
err="$(cd "$empty" && MI_DATA_ROOT="$empty/none" "$A" express-switch on 2>&1)"; rc=$?
[[ $rc -ne 0 && "$err" == *"no active quest cycle — run /mi-run first"* ]] && ok "$t" || ng "$t" "rc=$rc err=[$err]"

t="express-switch logs no ledger row when the set-top write fails"
sb="$(make_sandbox)"
python3 - "$sb/$PF_REL" <<'PYEOF'
import sys
p = sys.argv[1]
s = open(p).read()
open(p, 'w').write(s.replace('---\n', '---\nreview-backend: bogus\n', 1))
PYEOF
err="$(run_in "$sb" "$A" express-switch on 2>&1)"; rc=$?
if [[ $rc -ne 0 && "$err" == *"could not write express-mode"* ]] \
   && ! grep -qF 'express-mode-switch' "$sb/$LEDGER_REL" 2>/dev/null; then
  ok "$t"
else
  ng "$t" "rc=$rc err=[$err]"
fi

assert_contains "/mi-express command wraps auto.sh express-switch" commands/mi-express.md 'auto.sh" express-switch'
t="/mi-express fences use no positional \$<digit> reference"
if python3 - "$REPO_ROOT/commands/mi-express.md" <<'PYEOF'; then ok "$t"; else ng "$t" "found \$<digit> in a fence"; fi
import re, sys
s = open(sys.argv[1]).read()
fences = re.findall(r'```bash\n(.*?)```', s, re.S)
sys.exit(0 if fences and not any(re.search(r'\$\{?[0-9]', f) for f in fences) else 1)
PYEOF
assert_contains "README lists /mi-express" README.md '/mi-express'
assert_contains "project doc lists /mi-express" docs/millwright-inspector-project.md '/mi-express'

# SEL-004
t="is-on with no active feature prints no error"
sb="$(make_sandbox --auto)"
err="$(run_in "$sb" "$A" is-on 2>&1 >/dev/null)"; rc=$?
[[ $rc -eq 0 && -z "$err" ]] && ok "$t" || ng "$t" "rc=$rc err=[$err]"

t="is-on follows the mode pinned at activation, not a mid-feature switch; the next feature pins the new mode"
sb="$(make_sandbox --auto)"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" switch off >/dev/null 2>&1
if run_in "$sb" "$A" is-on >/dev/null 2>&1; then a=on; else a=off; fi
run_in "$sb" "$P" finish >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
if run_in "$sb" "$A" is-on >/dev/null 2>&1; then b=on; else b=off; fi
[[ "$a|$b" == "on|off" ]] && ok "$t" || ng "$t" "got $a|$b"

t="is-on stays off for a default feature after a mid-feature /mi-auto on"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
if run_in "$sb" "$A" is-on >/dev/null 2>&1; then ng "$t" "exit 0"; else ok "$t"; fi

t="planning-mode keeps the pinned copy after a mid-feature /mi-auto on <other>"
sb="$(make_sandbox)"
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" switch on brainstorming >/dev/null 2>&1
a="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
run_in "$sb" "$P" set planning-mode=brainstorming >/dev/null 2>&1
b="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
run_in "$sb" "$P" set planning-mode=none >/dev/null 2>&1
c="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$a|$b|$c" == "direct|brainstorming|direct" ]] && ok "$t" || ng "$t" "got $a|$b|$c"

t="planning-mode: a pinned feature with no feature-planning-mode reads brainstorming, not a later cycle pick"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
out="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$out" == "brainstorming" ]] && ok "$t" || ng "$t" "got $out"

t="pre-1.19.0 active record follows the live switches (is-on and planning-mode)"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
strip_pins "$sb"
if run_in "$sb" "$A" is-on >/dev/null 2>&1; then a=on; else a=off; fi
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
if run_in "$sb" "$A" is-on >/dev/null 2>&1; then b=on; else b=off; fi
c="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$a|$b|$c" == "off|on|direct" ]] && ok "$t" || ng "$t" "got $a|$b|$c"

t="reset carries feature-mode + feature-planning-mode and seeds diagram-prompt from them"
sb="$(make_sandbox)"
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" switch off >/dev/null 2>&1
run_in "$sb" "$P" reset >/dev/null 2>&1
a="$(run_in "$sb" "$P" get feature-mode 2>/dev/null)/$(run_in "$sb" "$P" get feature-planning-mode 2>/dev/null)/$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)"
run_in "$sb" "$P" finish >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" switch on brainstorming >/dev/null 2>&1
run_in "$sb" "$P" reset >/dev/null 2>&1
b="$(run_in "$sb" "$P" get feature-mode 2>/dev/null)/$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)"
if run_in "$sb" "$A" is-on >/dev/null 2>&1; then c=on; else c=off; fi
[[ "$a|$b|$c" == "auto/direct/auto|default/prompt|off" ]] && ok "$t" || ng "$t" "got $a|$b|$c"

t="reset of a pre-1.19.0 record adds no feature-mode and seeds diagram-prompt from auto-mode"
sb="$(make_sandbox --auto)"
run_in "$sb" "$P" activate >/dev/null 2>&1
strip_pins "$sb"
run_in "$sb" "$P" reset >/dev/null 2>&1
got="$(run_in "$sb" "$P" get feature-mode 2>/dev/null)/$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)"
[[ "$got" == "null/auto" ]] && ok "$t" || ng "$t" "got $got"

# SEL-005
t="mid-feature /mi-auto on prints the next-item line and leaves the active record untouched"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
before="$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)/$(run_in "$sb" "$P" get feature-mode 2>/dev/null)/$(run_in "$sb" "$P" get feature-planning-mode 2>/dev/null)"
out="$(run_in "$sb" "$A" switch on direct 2>/dev/null)"
after="$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)/$(run_in "$sb" "$P" get feature-mode 2>/dev/null)/$(run_in "$sb" "$P" get feature-planning-mode 2>/dev/null)"
want="auto mode ON (planning mode: direct) — remaining questions this cycle will be answered automatically
auto mode is on from the next todo item; alpha finishes in default mode. Use /mi-abort-workflow to stop it now."
if [[ "$out" == "$want" && "$before" == "$after" && "$after" == "prompt/default/null" ]] \
   && grep -qF '| 2 | /mi-auto | auto-mode-switch | small | main | auto-mode → on (planning mode: direct) |' "$sb/$LEDGER_REL"; then
  ok "$t"
else
  ng "$t" "out=[$out] before=$before after=$after"
fi

t="mid-feature /mi-express on|off prints the next-item line with the new cycle mode"
sb="$(make_sandbox --auto)"
run_in "$sb" "$P" activate >/dev/null 2>&1
a="$(run_in "$sb" "$A" express-switch on 2>/dev/null)"
b="$(run_in "$sb" "$A" express-switch off 2>/dev/null)"
want_a="$EXPRESS_ON
express mode is on from the next todo item; alpha finishes in auto mode. Use /mi-abort-workflow to stop it now."
want_b="express mode OFF
default mode is on from the next todo item; alpha finishes in auto mode. Use /mi-abort-workflow to stop it now."
if [[ "$a" == "$want_a" && "$b" == "$want_b" \
      && "$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)" == "auto" ]] \
   && grep -qF '| 2 | /mi-express | express-mode-switch | small | main | express-mode → on |' "$sb/$LEDGER_REL"; then
  ok "$t"
else
  ng "$t" "a=[$a] b=[$b]"
fi

t="a switch on a pre-1.19.0 active record prints no next-item line"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
strip_pins "$sb"
out="$(run_in "$sb" "$A" express-switch on 2>/dev/null)"
[[ "$out" == "$EXPRESS_ON" ]] && ok "$t" || ng "$t" "out=[$out]"

t="/mi-auto prose describes the next-todo-item rule, not an immediate switch"
if grep -qF 'affects the active feature immediately' "$REPO_ROOT/commands/mi-auto.md"; then
  ng "$t" "old 'immediately' sentence still in commands/mi-auto.md"
else
  assert_contains "$t" commands/mi-auto.md 'from the next todo item'
fi

# ---- Express mode start and mode prompt (1.19.0, SAP-001..003) -----------------

# in_order <file> <text>...: exit 0 when every text occurs in <file>, in this order.
in_order() {
  python3 - "$REPO_ROOT/$1" "${@:2}" <<'PYEOF'
import sys
body = open(sys.argv[1]).read()
pos = -1
for needle in sys.argv[2:]:
    i = body.find(needle, pos + 1)
    if i < 0: sys.exit(1)
    pos = i
PYEOF
}

# SAP-001
assert_contains "mi-run argument hint lists --express next to --auto" commands/mi-run.md \
  'argument-hint: "<journal-folder> [<journal-folder>...] [--archive-active] [--auto[=brainstorming|direct|auto]] [--express]"'
assert_contains "mi-run: only the exact token --express is the flag" commands/mi-run.md \
  'Only the exact token `--express` is the flag: a bare `express` or `--express=<anything>` is a journal folder name'
assert_contains "mi-run refuses --express with any form of auto, before anything is created" commands/mi-run.md \
  'When `--express` comes together with any form of auto — `--auto`, `--auto=<mode>`, or a bare `auto` read as the flag — print this and stop, before the planning-mode question below and before anything is created'
t="mi-run checks the --express/--auto conflict before the planning-mode question"
if in_order commands/mi-run.md '**One mode at a time.**' 'Which planning mode should auto mode use'; then ok "$t"
else ng "$t" "conflict check is not ahead of the planning-mode question"; fi
t="mi-run turns express mode on right after init, after the auto switch"
if in_order commands/mi-run.md "### Step 5 — Scaffold the cycle's" 'auto.sh" switch on <planning-mode>' \
     'When `--express` was given in Step 1' 'auto.sh" express-switch on' '### Step 6'; then ok "$t"
else ng "$t" "express-switch on is not in Step 5 after the auto switch"; fi
assert_contains "README /mi-run row lists --express next to --auto" README.md \
  '| `/mi-run <folder1> [<folder2> ...] [--auto[=brainstorming\|direct\|auto]] [--express]` |'

# SAP-002
t="auto.sh mode prints default with no quest cycle"
out="$(cd "$empty" && MI_DATA_ROOT="$empty/none" "$A" mode 2>&1)"; rc=$?
[[ $rc -eq 0 && "$out" == "default" ]] && ok "$t" || ng "$t" "rc=$rc out=[$out]"

t="auto.sh mode between features follows the cycle switches"
sb="$(make_sandbox)"
a="$(run_in "$sb" "$A" mode 2>&1)"
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
b="$(run_in "$sb" "$A" mode 2>&1)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
c="$(run_in "$sb" "$A" mode 2>&1)"
run_in "$sb" "$A" express-switch off >/dev/null 2>&1
d="$(run_in "$sb" "$A" mode 2>&1)"
[[ "$a|$b|$c|$d" == "default|auto|express|default" ]] && ok "$t" || ng "$t" "got $a|$b|$c|$d"

t="auto.sh mode with a feature active prints its pinned mode, not a mid-feature switch"
sb="$(make_sandbox)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
a="$(run_in "$sb" "$A" mode 2>&1)"
run_in "$sb" "$P" finish >/dev/null 2>&1
b="$(run_in "$sb" "$A" mode 2>&1)"
[[ "$a|$b" == "express|auto" ]] && ok "$t" || ng "$t" "got $a|$b"

t="auto.sh mode on a pre-1.19.0 active record follows the live auto switch"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
strip_pins "$sb"
a="$(run_in "$sb" "$A" mode 2>&1)"
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
b="$(run_in "$sb" "$A" mode 2>&1)"
[[ "$a|$b" == "default|auto" ]] && ok "$t" || ng "$t" "got $a|$b"

t="mode words run through Step 2B's backends leave exactly the named mode on"
# Step 2B item 2.5's table: express / default / auto <planning-mode>, from each mode.
got=""
for start in default auto express; do
  for word in express default auto-direct; do
    sb="$(make_sandbox)"
    case "$start" in
      auto)    run_in "$sb" "$A" switch on brainstorming >/dev/null 2>&1 ;;
      express) run_in "$sb" "$A" express-switch on >/dev/null 2>&1 ;;
    esac
    case "$word:$start" in
      express:express|default:default) ;;
      express:*)       run_in "$sb" "$A" express-switch on >/dev/null 2>&1 ;;
      default:auto)    run_in "$sb" "$A" switch off >/dev/null 2>&1 ;;
      default:express) run_in "$sb" "$A" express-switch off >/dev/null 2>&1 ;;
      auto-direct:*)   run_in "$sb" "$A" switch on direct >/dev/null 2>&1 ;;
    esac
    m="$(run_in "$sb" "$A" mode 2>/dev/null)"
    [[ "$m" == "auto" ]] && m="auto-$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
    both="$(run_in "$sb" "$P" get-top auto-mode 2>/dev/null)$(run_in "$sb" "$P" get-top express-mode 2>/dev/null)"
    [[ "$both" == "truetrue" ]] && m="$m(both-on)"
    got="$got$m,"
  done
done
want="express,default,auto-direct,express,default,auto-direct,express,default,auto-direct,"
[[ "$got" == "$want" ]] && ok "$t" || ng "$t" "got $got"

assert_contains "item 5 shows the mode prompt" commands/mi-continue.md \
  '> "Mode: **<mode>**. Reply `/mi-continue` to keep it, or add `default`, `auto [brainstorming|direct|auto]` or `express` to switch (e.g. `/mi-continue express`)."'
t="the mode prompt follows the order prompt, whose sentence is unchanged"
if in_order commands/mi-continue.md "$(cat "$FIX/prompts-off/queue-order.txt")" '**Mode prompt.**' '"Mode: **<mode>**.'; then ok "$t"
else ng "$t" "mode prompt is not after the order prompt"; fi
assert_contains "Step 2B takes the mode word out before any order check" commands/mi-continue.md \
  'Take it out first, before any order check'
assert_contains "Step 2B: a mode word is never a feature name" commands/mi-continue.md \
  'A mode word is never read as a feature name.'
t="Step 2B applies the mode word after the order checks and before queue-rationale.md is written"
if in_order commands/mi-continue.md '### Pre-flight Step 2B' '2. **Validate the order.**' \
     'check-feature-test-pin' '2.5. **Apply the mode word.**' "3. **Write the cycle's \`queue-rationale.md\`.**" \
     '5. **Auto-fire `/mi-apply-impact`.**'; then ok "$t"
else ng "$t" "item 2.5 is not between the order checks and item 3"; fi
assert_contains "Step 2B: a refused reply switches nothing" commands/mi-continue.md \
  'Runs only once item 2 has accepted the order — a refused reply switches nothing.'

# SAP-003
assert_contains "item 7: a first batch stops for the mode prompt in every mode" commands/mi-continue.md \
  'a first batch waits for the reply to the mode prompt in every mode'
t="/mi-continue fences use no positional \$<digit> reference (it takes the mode word as an argument)"
if python3 - "$REPO_ROOT/commands/mi-continue.md" <<'PYEOF'; then ok "$t"; else ng "$t" "found \$<digit> in a fence"; fi
import re, sys
s = open(sys.argv[1]).read()
fences = re.findall(r'```bash\n(.*?)```', s, re.S)
sys.exit(0 if fences and not any(re.search(r'\$\{?[0-9]', f) for f in fences) else 1)
PYEOF
assert_contains "project doc lists auto.sh mode" docs/millwright-inspector-project.md '`mode` (1.19.0'

t="queue-rationale.md with no status:/batch: line reads as confirmed batch 1 (Step 2A item 6, Step 2B)"
# Runs both fences as written, with quest.sh dir swapped for a temp folder.
# A first-batch file (Step 2B case (a)) has neither line; frontmatter.sh get
# prints `null` for them, which the old `|| echo confirmed` never caught.
fences="$(python3 - "$REPO_ROOT/commands/mi-continue.md" <<'PYEOF2'
import re, sys
s = open(sys.argv[1]).read()
fs = re.findall(r'```bash\n(.*?)```', s, re.S)
item6 = next((f for f in fs if 'append-draft-batch' in f), '')
step2b = next((f for f in fs if 'qr_status="missing"' in f), '')
sub = lambda f: re.sub(r'^\s*quest_dir="\$\(.*quest\.sh"? dir\)"$', 'quest_dir="$QR_DIR"', f, flags=re.M)
print(sub(item6) + '\n#----\n' + sub(step2b))
PYEOF2
)"
item6="${fences%%#----*}"; step2b="${fences#*#----}"
qr_dir="$(mktemp -d)"; SANDBOXES+=("$qr_dir")
printf -- '---\nid: 11111111-1111-4111-8111-111111111111\nfeatures: [a, b]\n---\n\n## Batch 1 — 2026-12-05\n' \
  > "$qr_dir/queue-rationale.md"
r1="$(CLAUDE_PLUGIN_ROOT="$REPO_ROOT" QR_DIR="$qr_dir" bash -c "$item6" 2>&1 | cut -d' ' -f1-2)"
r2="$(CLAUDE_PLUGIN_ROOT="$REPO_ROOT" QR_DIR="$qr_dir" bash -c "$step2b" 2>&1)"
printf -- '---\nid: 11111111-1111-4111-8111-111111111111\nfeatures: [a, b, c]\nbatch: 2\nstatus: draft\n---\n' \
  > "$qr_dir/queue-rationale.md"
r3="$(CLAUDE_PLUGIN_ROOT="$REPO_ROOT" QR_DIR="$qr_dir" bash -c "$item6" 2>&1)"
r4="$(CLAUDE_PLUGIN_ROOT="$REPO_ROOT" QR_DIR="$qr_dir" bash -c "$step2b" 2>&1)"
got="$r1|$r2|$r3|$r4"
want="append-draft-batch: yes|queue-rationale: status=confirmed batch=1||queue-rationale: status=draft batch=2"
[[ "$got" == "$want" ]] && ok "$t" || ng "$t" "got [$got]"

# ---- Express mode auto answers (1.19.0, ANS-001..007) -------------------------

# write_pre_211 <sb> <auto-mode> <express-mode> [<feature-mode line>]: a progress.md
# written by hand in the shape a pre-1.19.0 release left it — an active block that
# never had a feature-mode key (or, with the 4th argument, a hand-edited one).
write_pre_211() {
  cat > "$1/$PF_REL" <<EOF
---
id: 22222222-2222-4222-8222-222222222222
todo-list-id: $UUID1
auto-mode: $2
express-mode: $3
queue:
- beta
completed: []
active:
  feature: alpha
  branch: null
  current-stage: 2
  sub-flow: none
  base-commit: null
  execution-mode: none
  planning-mode: brainstorming
  review-mode: none
  review-mode-suggestion: none
  diagram-prompt: prompt
  implementation-diagrams-skipped: false
  implementation-completed: false
  inspector-review-completed: false
  manual-test-state: none
  manual-test-failure-policy: none
${4:-}
---

# Workflow progress
EOF
}

# on_off <sb>: prints on when auto.sh is-on exits 0, else off.
on_off() { if run_in "$1" "$A" is-on >/dev/null 2>&1; then echo on; else echo off; fi; }

# ANS-004
t="is-on exits 0 between features with express-mode true, with empty stderr"
sb="$(make_sandbox)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
err="$(run_in "$sb" "$A" is-on 2>&1 >/dev/null)"; rc=$?
[[ $rc -eq 0 && -z "$err" ]] && ok "$t" || ng "$t" "rc=$rc err=[$err]"

t="is-on exits 0 for a feature pinned express, also after a later /mi-express off"
sb="$(make_sandbox)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
a="$(on_off "$sb")"
run_in "$sb" "$A" express-switch off >/dev/null 2>&1
b="$(on_off "$sb")"
run_in "$sb" "$P" finish >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
c="$(on_off "$sb")"
[[ "$a|$b|$c" == "on|on|off" ]] && ok "$t" || ng "$t" "got $a|$b|$c"

t="is-on exits 1 in default mode, between features and with a feature active"
sb="$(make_sandbox)"
a="$(on_off "$sb")"
run_in "$sb" "$P" activate >/dev/null 2>&1
b="$(on_off "$sb")"
[[ "$a|$b" == "off|off" ]] && ok "$t" || ng "$t" "got $a|$b"

t="is-on with no quest cycle exits 1 with empty stderr"
err="$(cd "$empty" && MI_DATA_ROOT="$empty/none" "$A" is-on 2>&1)"; rc=$?
[[ $rc -eq 1 && -z "$err" ]] && ok "$t" || ng "$t" "rc=$rc err=[$err]"

t="auto mode still exits 0 between features and pinned, as before"
sb="$(make_sandbox --auto)"
a="$(on_off "$sb")"
run_in "$sb" "$P" activate >/dev/null 2>&1
b="$(on_off "$sb")"
[[ "$a|$b" == "on|on" ]] && ok "$t" || ng "$t" "got $a|$b"

t="a pre-1.19.0 record with no feature-mode key follows the live auto-mode switch, never express"
sb="$(make_sandbox)"
write_pre_211 "$sb" false true
a="$(on_off "$sb")/$(run_in "$sb" "$A" mode 2>/dev/null)"
write_pre_211 "$sb" true false
b="$(on_off "$sb")/$(run_in "$sb" "$A" mode 2>/dev/null)"
write_pre_211 "$sb" false false
c="$(on_off "$sb")/$(run_in "$sb" "$A" mode 2>/dev/null)"
[[ "$a|$b|$c" == "off/default|on/auto|off/default" ]] && ok "$t" || ng "$t" "got $a|$b|$c"

t="a hand-edited feature-mode: null is never read as express"
sb="$(make_sandbox)"
write_pre_211 "$sb" false true "  feature-mode: null"
got="$(on_off "$sb")/$(run_in "$sb" "$A" mode 2>/dev/null)/$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$got" == "off/default/brainstorming" ]] && ok "$t" || ng "$t" "got $got"

t="auto.sh switch status still reports the auto switch alone in express"
sb="$(make_sandbox)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
out="$(run_in "$sb" "$A" switch status 2>/dev/null)"
[[ "$out" == "auto mode: off" ]] && ok "$t" || ng "$t" "out=[$out]"

assert_contains "is-on usage comment names express" scripts/auto.sh \
  'exit 0 when the mode in force is auto or'
assert_contains "project doc: is-on is on in express too" docs/millwright-inspector-project.md \
  '`auto.sh is-on` exits 0 when the mode
in force is auto **or** express'
t="project doc no longer says other is-on sites mean auto mode alone"
if grep -qF 'site still means' "$REPO_ROOT/docs/millwright-inspector-project.md"; then
  ng "$t" "old 'auto mode alone' sentence still present"
else ok "$t"; fi

# ANS-001
t="planning-mode prints direct for an express feature whose own pick is brainstorming"
sb="$(make_sandbox)"
run_in "$sb" "$A" switch on brainstorming >/dev/null 2>&1
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$P" set planning-mode=brainstorming >/dev/null 2>&1
a="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
run_in "$sb" "$A" switch on brainstorming >/dev/null 2>&1
b="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$a|$b" == "direct|direct" ]] && ok "$t" || ng "$t" "got $a|$b"

t="planning-mode prints direct between features with express-mode true"
sb="$(make_sandbox)"
run_in "$sb" "$A" switch on auto >/dev/null 2>&1
a="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
b="$(run_in "$sb" "$A" planning-mode 2>/dev/null)"
[[ "$a|$b" == "auto|direct" ]] && ok "$t" || ng "$t" "got $a|$b"

# ANS-006
t="express: create-branch on an empty GIT BRANCH and a dirty tracked file exits 3 and stays put"
sb="$(make_sandbox)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
cfg="$(cfg_file "$sb")"
echo changed >> "$sb/README.md"
on="$(on_off "$sb")"
out="$(run_in "$sb" "$A" create-branch alpha "$cfg" 2>/dev/null)"; rc=$?
if [[ "$on" == "on" && $rc -eq 3 \
      && "$out" == "auto: uncommitted changes — commit or stash, then /mi-continue" \
      && "$(cd "$sb" && git rev-parse --abbrev-ref HEAD)" == "main" ]]; then
  ok "$t"
else
  ng "$t" "is-on=$on rc=$rc out=[$out]"
fi

# ANS-007
t="express-switch on prints the auto_clear note every time, also when express is already on"
sb="$(make_sandbox)"
a="$(run_in "$sb" "$A" express-switch on 2>/dev/null)"
b="$(run_in "$sb" "$A" express-switch on 2>/dev/null)"
c="$(run_in "$sb" "$A" express-switch off 2>/dev/null)$(run_in "$sb" "$A" express-switch 2>/dev/null)"
[[ "$a" == "$EXPRESS_ON" && "$b" == "$EXPRESS_ON" && "$c" != *auto_clear* ]] && ok "$t" || ng "$t" "a=[$a] b=[$b] c=[$c]"
XNOTE="Express clears at each gate only while the plugin's \`auto_clear\` setting is on (the default); with it off, each gate stops for you."
assert_contains "mi-run quotes the express-switch on output with the note" commands/mi-run.md \
  "It prints \`express mode ON\`, then the line \"$XNOTE\""
assert_contains "/mi-express relays the note" commands/mi-express.md "$XNOTE"
assert_contains "project doc quotes the note" docs/millwright-inspector-project.md "$XNOTE"

# ANS-001/002/003/006 prose: express-only answers key on feature-mode, never on is-on.
# express_block <file> <needle>: exit 0 when the **Express mode** paragraph holding
# <needle> checks `progress.sh" get feature-mode`, calls no is-on, and says auto mode
# keeps its stop ("never `auto.sh is-on`").
express_block() {
  python3 - "$REPO_ROOT/$1" "$2" <<'PYEOF2'
import sys
s = open(sys.argv[1]).read()
i = s.find(sys.argv[2])
start = s.rfind('**Express mode', 0, i)
end = s.find('never `auto.sh is-on`', i)
if i < 0 or start < 0 or end < 0:
    sys.exit(1)
chunk = s[start:end]
sys.exit(0 if 'progress.sh" get feature-mode' in chunk and 'auto.sh" is-on' not in chunk else 1)
PYEOF2
}
for spec in "commands/mi-apply-impact.md|\"blueprint approval\" \"/mi-continue\" --cmd /mi-apply-impact" \
            "commands/mi-plan-implementation.md|\"git branch\" \"<branch>\" --cmd /mi-plan-implementation" \
            "commands/mi-continue.md|\"catalog suggestions\" \"none\" --cmd /mi-continue" \
            "commands/mi-continue.md|\"catalog install failed\" \"continue\" --cmd /mi-continue"; do
  f="${spec%%|*}"; n="${spec#*|}"
  t="express answer in $f checks feature-mode, not is-on: $n"
  if express_block "$f" "$n"; then ok "$t"; else ng "$t" "no express block with feature-mode check"; fi
done

t="mi-plan-implementation: the git-branch answer is recorded only after the Edit, in a later step"
if in_order commands/mi-plan-implementation.md 'The first candidate is the first line left after the filtering above.' \
     'with `Edit`' 'Only once that `Edit` has succeeded — in a later step, never in the same batch of tool calls' \
     '"git branch" "<branch>"' 'Then continue to validation below (the main/master refusal included).'; then ok "$t"
else ng "$t" "order wrong"; fi

t="mi-plan-implementation: the multi-branch prompt is unchanged for default and auto mode"
if in_order commands/mi-plan-implementation.md 'For any other value, warn and stop until the inspector narrows to one:' \
     '**One branch per feature.**' "Wait for the inspector's reply. If they name one branch, use \`Edit\` to rewrite the section"; then ok "$t"
else ng "$t" "prompt moved or changed"; fi

assert_contains "mi-apply-impact: express hides the planning note" commands/mi-apply-impact.md \
  'leave `planning_note` empty and omit its line — express always implements in `direct` mode'
assert_contains "mi-apply-impact: Phase E still stops in express" commands/mi-apply-impact.md \
  'The `/mi-blueprint-review` Phase E scope-expansion gate earlier in this command still stops in express'
assert_contains "mi-apply-impact: default and auto mode keep the approval stop" commands/mi-apply-impact.md \
  'Outside express mode, do NOT auto-advance to stage 3 without `/mi-continue` — in default and auto mode this is the mandatory review gate'
t="mi-apply-impact: the express approval comes after the hand-off message and before the stop"
if in_order commands/mi-apply-impact.md '> ${stop_summary}"' '**Express mode — approval is answered.**' \
     'invoke `/mi-continue` yourself' 'Then stop and wait.'; then ok "$t"
else ng "$t" "express approval is not between the message and the stop"; fi
assert_contains "mi-plan-implementation: the dirty-tree halt is not an express pause point" commands/mi-plan-implementation.md \
  'Express mode halts here the same way: this is a failed precondition, not one of express mode'"'"'s pause points, and no express answer covers it.'
assert_contains "mi-plan-implementation: express always plans direct" commands/mi-plan-implementation.md \
  'In express mode it always prints `direct`, so express never runs brainstorming or the size suggestion.'
assert_contains "mi-continue: the failed install answer is recorded only after the failure" commands/mi-continue.md \
  'Only after the install has actually failed, record it:'

# ---- Status line: the AUTO / EXPRESS badge (1.19.0, from MIDM e7cc219) ------------
# v1's status line is scripts/info-bar.sh. It reads the mode the way auto.sh
# is-on does: an active feature's pinned feature-mode, else (a pre-1.19.0
# record) the live auto-mode alone; between features the two cycle switches,
# auto winning.

IB="$REPO_ROOT/scripts/info-bar.sh"
# bar <sandbox>: the status line info-bar.sh prints for that project.
bar() {
  printf '{"workspace":{"project_dir":"%s"}}' "$1" \
    | MI_DATA_ROOT="$1/millwright-inspector" bash "$IB" 2>&1
}
CYCLE_LINE="mi-workflow · cycle 2026-09-25-demo · Stage 1 · quest generated"
ALPHA_LINE="mi-workflow · alpha · Stage 2 · blueprint"

t="info-bar: a cycle between features shows EXPRESS"
sb="$(make_sandbox)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
out="$(bar "$sb")"
[[ "$out" == "$CYCLE_LINE EXPRESS" ]] && ok "$t" || ng "$t" "out=[$out]"

t="info-bar: auto wins when both switches are on"
sb="$(make_sandbox)"
run_in "$sb" "$P" set-top auto-mode=true express-mode=true >/dev/null 2>&1
out="$(bar "$sb")"
[[ "$out" == "$CYCLE_LINE AUTO" ]] && ok "$t" || ng "$t" "out=[$out]"

t="info-bar: a feature pinned express keeps EXPRESS after /mi-express off"
sb="$(make_sandbox)"
run_in "$sb" "$A" express-switch on >/dev/null 2>&1
run_in "$sb" "$P" activate >/dev/null 2>&1
a="$(bar "$sb")"
run_in "$sb" "$A" express-switch off >/dev/null 2>&1
b="$(bar "$sb")"
[[ "$a|$b" == "$ALPHA_LINE EXPRESS|$ALPHA_LINE EXPRESS" ]] && ok "$t" || ng "$t" "got [$a|$b]"

t="info-bar: a default feature shows no AUTO after a mid-feature /mi-auto on"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
run_in "$sb" "$A" switch on direct >/dev/null 2>&1
out="$(bar "$sb")"
[[ "$out" == "$ALPHA_LINE" ]] && ok "$t" || ng "$t" "out=[$out]"

t="info-bar: a pre-1.19.0 record follows only the live auto-mode switch"
sb="$(make_sandbox)"
run_in "$sb" "$P" activate >/dev/null 2>&1
strip_pins "$sb"
run_in "$sb" "$P" set-top express-mode=true >/dev/null 2>&1
a="$(bar "$sb")"
run_in "$sb" "$P" set-top auto-mode=true express-mode=false >/dev/null 2>&1
b="$(bar "$sb")"
[[ "$a|$b" == "$ALPHA_LINE|$ALPHA_LINE AUTO" ]] && ok "$t" || ng "$t" "got [$a|$b]"

# ---- Express mode pause points (1.19.0, PAU-001..003) ---------------------------
WF=templates/walkthrough-format.md

# PAU-003: the shared format file
t="walkthrough format: the seven parts, in order"
if in_order "$WF" '1. **Title**' '2. **Explanation**' '3. **Summary**' '4. **Example**' \
     '5. **Impact**' '6. **Suggested fix**' '7. **Suggested fix example**'; then ok "$t"
else ng "$t" "parts missing or out of order"; fi
for needle in '`<ID> [<severity>, <target>]`' 'two or three simple sentences' \
  'three words at most' '**Summary** — one sentence.' 'one or two lines, non-technical' \
  'at most two sentences' 'before and after, a few lines each' 'Present items one per reply' \
  'the answer the millwright recommends' 'what the code does under the assumption in use' \
  "the finding's \`suggested-fix\`"; do
  assert_contains "walkthrough format keeps: $needle" "$WF" "$needle"
done
t="walkthrough format holds the item layout only, no pause's question or answer handling"
if ! grep -qF -e 'apply, decline or keep' -e 'deferred-questions.sh' -e 'auto: open point' "$REPO_ROOT/$WF"; then ok "$t"
else ng "$t" "a pause's question or answer handling moved into $WF"; fi

t="Phase E reads the shared file between its opening reply and its question"
if in_order commands/mi-blueprint-review.md 'Applying all <N> would add roughly' \
     '"$CLAUDE_PLUGIN_ROOT/templates/walkthrough-format.md"' '<F-NNN> — reply apply, decline or keep.' \
     '(apply rest / decline rest'; then ok "$t"
else ng "$t" "read missing or out of place"; fi
t="Phase E no longer inlines the seven-part list"
if ! grep -qF -e '- **Suggested fix example** —' -e '- **Impact** —' "$REPO_ROOT/commands/mi-blueprint-review.md"; then ok "$t"
else ng "$t" "inline list still in commands/mi-blueprint-review.md"; fi
assert_contains "scriptorium keeps its own seven-part list" commands/mi-scriptorium.md '7. **Suggested fix example**'

# PAU-001: Phase E stops in every mode
t="Phase E has no auto.sh, feature-mode or express branch"
if python3 - "$REPO_ROOT/commands/mi-blueprint-review.md" <<'PYEOF'
import sys
s = open(sys.argv[1]).read()
a = s.find('### Step 5.5 — Phase E')
b = s.find('### Step 6', a)
chunk = s[a:b] if a >= 0 and b > a else ''
sys.exit(0 if chunk and not any(w in chunk for w in ('auto.sh', 'feature-mode', 'express', 'Express')) else 1)
PYEOF
then ok "$t"; else ng "$t" "Phase E gained a mode branch"; fi
assert_contains "project doc names the express pause points" docs/millwright-inspector-project.md \
  '**Express pause points** *(1.19.0)*. Express mode stops for the inspector at exactly three'
assert_contains "README names where express stops" README.md \
  '**Where express stops.** Express waits for you at exactly three points'

# PAU-002: rule 4's express-only line
t="chain rules: rule 4 reads the shared file only when feature-mode prints exactly express"
if in_order "$RULES" '4. **Walk through issues one item per reply.**' \
     '`"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get feature-mode` prints exactly `express`' \
     '"$CLAUDE_PLUGIN_ROOT/templates/walkthrough-format.md"' 'leaves' 'this rule as written' \
     'deferred-questions.sh" answer' '5. **Finishing.**'; then ok "$t"
else ng "$t" "line missing or outside rule 4"; fi
t="chain rules: the express line has no || default"
if ! grep -qF '|| echo' "$REPO_ROOT/$RULES"; then ok "$t"; else ng "$t" "'|| echo' in $RULES"; fi
t="the express walkthrough line lives in the template only"
if ! grep -qF 'walkthrough-format.md' "$REPO_ROOT/commands/mi-implement.md" \
   && ! grep -qF 'walkthrough-format.md' "$REPO_ROOT/commands/mi-plan-implementation.md"; then ok "$t"
else ng "$t" "walkthrough-format.md named in mi-implement.md or mi-plan-implementation.md"; fi

# The rule-4 condition, read from each kind of record: only an express-pinned feature
# prints exactly `express`; a pre-1.19.0 record prints null even with express-mode on.
is_express() { [[ "$(run_in "$1" "$P" get feature-mode 2>/dev/null)" == "express" ]] && echo y || echo n; }
t="rule 4's condition holds for express only — not default, auto, a pre-1.19.0 record or no feature"
sb="$(make_sandbox)"; run_in "$sb" "$A" express-switch on >/dev/null 2>&1
gap="$(is_express "$sb")"
run_in "$sb" "$P" activate >/dev/null 2>&1; e="$(is_express "$sb")"
sb="$(make_sandbox)"; run_in "$sb" "$P" activate >/dev/null 2>&1; d="$(is_express "$sb")"
sb="$(make_sandbox --auto)"; run_in "$sb" "$P" activate >/dev/null 2>&1; au="$(is_express "$sb")"
sb="$(make_sandbox)"; write_pre_211 "$sb" false true
pre="$(is_express "$sb")/$(run_in "$sb" "$P" get feature-mode 2>/dev/null)"
[[ "$e|$d|$au|$pre|$gap" == "y|n|n|n/null|n" ]] && ok "$t" || ng "$t" "got $e|$d|$au|$pre|$gap"

# ---- Express mode skips diagram rendering (1.19.0, SKD-001..003) ----------------
GID=commands/mi-generate-implementation-diagrams.md
MDD=commands/mi-draw-diagrams.md
BR=docs/blueprint-regeneration.md
C="$REPO_ROOT/scripts/commits.sh"

# fence_after <file> <marker>: print the first ```bash fence after <marker>.
fence_after() {
  python3 - "$REPO_ROOT/$1" "$2" <<'PYEOF2'
import re, sys
s = open(sys.argv[1]).read()
i = s.find(sys.argv[2])
m = re.compile(r'```bash\n(.*?)```', re.S).search(s, i) if i >= 0 else None
if not m:
    sys.exit(1)
print(m.group(1), end='')
PYEOF2
}

# mode_sb <default|auto|express>: a sandbox with alpha activated in that mode.
mode_sb() {
  local sb
  if [[ "$1" == auto ]]; then sb="$(make_sandbox --auto)"; else sb="$(make_sandbox)"; fi
  [[ "$1" == express ]] && run_in "$sb" "$A" express-switch on >/dev/null 2>&1
  run_in "$sb" "$P" activate >/dev/null 2>&1
  printf '%s' "$sb"
}

# SKD-001
t="mi-apply-impact Step 1: express logs skip, auto logs auto, default logs nothing; diagram-prompt untouched"
blk="$(fence_after commands/mi-apply-impact.md '**Express mode, then auto mode.**')"
got=""
for m in express auto default; do
  sb="$(mode_sb "$m")"; SANDBOXES+=("$sb")
  out="$(run_in "$sb" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" bash -c "$blk" 2>/dev/null)"
  got+="$m=[$out|$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)] "
done
want="express=[auto: blueprint diagrams → skip|prompt] auto=[auto: blueprint diagrams → auto|auto] default=[|prompt] "
[[ "$got" == "$want" ]] && ok "$t" || ng "$t" "got $got"
t="blueprint runbook: the express skip opens Step C, before the C.0 prompt"
if in_order "$BR" '## Step C — Generate requirement-level diagrams' '**Express mode.**' \
     'skip all of Step C: no C.0 prompt, no C.1 `blueprint-diagrammer` spawn, no C.2 `diagrams/README.md`' \
     '### Step C.0'; then ok "$t"; else ng "$t" "express paragraph missing or misplaced"; fi
assert_contains "mi-apply-impact: Step 2 sends express past Step C" commands/mi-apply-impact.md \
  'In express mode Step C does not run'
assert_prompt_kept_text() {  # <name> <file> <literal>: a default-mode prompt line is still there
  assert_contains "default: $1 prompt kept in $2" "$2" "$3"
}
assert_prompt_kept_text "C.0" "$BR" '>   - `auto` — generate, and don'"'"'t ask again for diagrams during the rest of this feature'"'"'s workflow'

# SKD-002
for spec in "$MC|\"refresh diagrams\" \"n\" --cmd /mi-continue" \
            "$MC|\"generate skipped diagrams\" \"n\" --cmd /mi-continue" \
            "$MC|\"diagrams missing\" \"n\" --cmd /mi-continue" \
            "$MDD|change-summary-only path of \`mi-generate-implementation-diagrams.md\`" \
            "$GID|this command draws no diagrams" \
            "$BR|skip all of Step C"; do
  f="${spec%%|*}"; n="${spec#*|}"
  t="express answer in $f checks feature-mode, not is-on: $n"
  if express_block "$f" "$n"; then ok "$t"; else ng "$t" "no express block with feature-mode check"; fi
done
t="Review-Resume 2.5: each express n comes before the auto y of the same prompt"
if in_order "$MC" '### Review-Resume Step 2.5' '"refresh diagrams" "n"' '"refresh diagrams" "y"' \
     '"generate skipped diagrams" "n"' '"generate skipped diagrams" "y"' '"diagrams missing" "n"' \
     'diagrams-fresh returned `missing` for'; then ok "$t"; else ng "$t" "order wrong"; fi
t="Review-Resume 2.5: the express answers sit just before their prompts"
if before_fixture rr-stale "$MC" '"refresh diagrams" "n"' && before_fixture rr-skipped "$MC" '"generate skipped diagrams" "n"'; then
  ok "$t"; else ng "$t" "express answer not within the 1500 chars before its prompt"; fi
t="Review-Resume 2.5: missing keeps no auto answer, so auto mode still prompts"
if python3 - "$REPO_ROOT/$MC" <<'PYEOF2'; then ok "$t"; else ng "$t" "auto paragraph found in the missing branch"; fi
import sys
s = open(sys.argv[1]).read()
a = s.find('- **`missing`** (exit non-zero)')
b = s.find('diagrams-fresh returned `missing` for', a)
sys.exit(0 if a >= 0 and b > a and '**Auto mode.**' not in s[a:b] else 1)
PYEOF2
assert_contains "default: missing prompt kept" "$MC" '>   - `abort` — invoke `/mi-abort-workflow` for a clean recovery."'
t="mi-draw-diagrams: the express branch opens Step 1.5, before both prompts"
if in_order "$MDD" '### Step 1.5' '**Express mode.**' '"generate skipped diagrams" "y"' '**Stage-4 prompt**'; then
  ok "$t"; else ng "$t" "express paragraph missing or after a prompt"; fi
assert_contains "Resume Step 5 notes the express path" "$MC" \
  'In express mode `/mi-draw-diagrams` runs only the generator'"'"'s change-summary-only path'
assert_contains "feature-test step 5 notes the express path" "$MC" \
  'it takes its change-summary-only path (its Step 1.6)'
t="no express paragraph sets diagram-prompt=auto"
if python3 - "$REPO_ROOT" "$MC" "$MDD" "$GID" "$BR" commands/mi-apply-impact.md <<'PYEOF2'; then ok "$t"; else ng "$t" "an express paragraph writes diagram-prompt"; fi
import re, sys
root = sys.argv[1]
for f in sys.argv[2:]:
    s = open(root + '/' + f).read()
    for m in re.finditer(r'\*\*Express mode', s):
        ends = [e for e in (s.find('For any other value', m.start()), s.find('\n\n**', m.start() + 1)) if e > 0]
        para = s[m.start():min(ends) if ends else len(s)]
        if 'set "diagram-prompt' in para or 'diagram-prompt=auto"' in para:
            sys.exit(1)
PYEOF2

# SKD-003
t="generator Step 1: express creates no implementation/diagrams/, other modes do"
blk="$(fence_after "$GID" '### Step 1 — Resolve inputs')"
got=""
for m in express auto default; do
  sb="$(mode_sb "$m")"; SANDBOXES+=("$sb")
  run_in "$sb" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" bash -c "$blk" >/dev/null 2>&1
  [[ -d "$sb/millwright-inspector/workflow-stream/alpha/implementation/diagrams" ]] && got+="$m=dir " || got+="$m=none "
done
[[ "$got" == "express=none auto=dir default=dir " ]] && ok "$t" || ng "$t" "got $got"
assert_contains "generator Step 2.1 builds summary_file directly" "$GID" \
  'summary_file="$data_root/workflow-stream/$active_feature/implementation/change-summary.md"'
t="generator no longer builds summary_file through \$dest_dir/../"
if ! grep -qF 'dest_dir/../change-summary.md' "$REPO_ROOT/$GID"; then ok "$t"; else ng "$t" "old path still present"; fi
t="generator Step 1.6 names the express path's steps, in order"
if in_order "$GID" '### Step 1.6 — Express mode: change-summary-only path' '**Step 1.5** — skipped' \
     '**Steps 2.1–2.2** — run as written' '**Step 2.3** — spawn the sub-agent only when `summary_state=stale-or-missing`' \
     '**Step 2.4** — its express check' '**Step 3** — skipped' '**Step 4** — its express closing line' \
     'The express test is independent of `ft_mode`' '### Step 1.5'; then ok "$t"; else ng "$t" "list missing or out of order"; fi
assert_contains "generator prompt: express Phase 1 only" "$GID" \
  '**When this is an express-mode invocation** (`express: true`) — **Express mode — Phase 1 only.** Do Phase 1 below and stop there.'
assert_contains "generator prompt carries the express input" "$GID" '- express: <express_flag>'
assert_contains "generator Step 3 is skipped in express" "$GID" '**Express mode skips this step** (Step 1.6): there is no diagrams folder to describe.'
assert_contains "generator prints the express closing line" "$GID" \
  '> "Change summary written; implementation diagrams skipped (express mode)."'
assert_contains "mi-draw-diagrams passes the express closing line through" "$MDD" \
  'In express mode it prints `Change summary written; implementation diagrams skipped (express mode).` instead.'
assert_contains "implementation-analyst does part (1) only in express" agents/implementation-analyst.md \
  'When the prompt passes `express: true` (express mode), do part (1) only'

t="generator Step 2.4 (express): a valid summary sets the marker; diagrams-fresh prints skipped, change-summary-fresh passes"
blk="$(fence_after "$GID" '**Express mode** (Step 1.6): check only the change summary')"
sb="$(mode_sb express)"; SANDBOXES+=("$sb")
head="$(cd "$sb" && git rev-parse HEAD)"
run_in "$sb" "$P" set "base-commit=$head" >/dev/null 2>&1
sf="$sb/millwright-inspector/workflow-stream/alpha/implementation/change-summary.md"
run_in "$sb" "$FM" init change-summary "$sf" "REQUIREMENTS_FIELD=!RAW!requirements-id: $UUID1" \
  FEATURE=alpha "BASE_COMMIT=$head" "HEAD=$head" >/dev/null 2>&1
run_in "$sb" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" bash -c "$blk" >/dev/null 2>&1; rc=$?
mk="$(run_in "$sb" "$P" get implementation-diagrams-skipped 2>/dev/null)"
fr="$(run_in "$sb" "$C" diagrams-fresh alpha 2>/dev/null)"
if run_in "$sb" "$C" change-summary-fresh alpha >/dev/null 2>&1; then cs=fresh; else cs=stale; fi
dp="$(run_in "$sb" "$P" get diagram-prompt 2>/dev/null)"
dd="$([[ -e "$sb/millwright-inspector/workflow-stream/alpha/implementation/diagrams" ]] && echo dir || echo none)"
[[ "$rc|$mk|$fr|$cs|$dp|$dd" == "0|true|skipped|fresh|prompt|none" ]] && ok "$t" || ng "$t" "got $rc|$mk|$fr|$cs|$dp|$dd"

t="generator Step 2.4 (express): no summary fails and leaves the marker unset"
sb="$(mode_sb express)"; SANDBOXES+=("$sb")
run_in "$sb" env CLAUDE_PLUGIN_ROOT="$REPO_ROOT" bash -c "$blk" >/dev/null 2>&1; rc=$?
mk="$(run_in "$sb" "$P" get implementation-diagrams-skipped 2>/dev/null)"
[[ $rc -ne 0 && "$mk" == "false" ]] && ok "$t" || ng "$t" "rc=$rc marker=$mk"

for f in "$GID" "$MDD"; do
  t="$f fences use no positional \$<digit> reference (loaded through the Skill tool)"
  if python3 - "$REPO_ROOT/$f" <<'PYEOF'; then ok "$t"; else ng "$t" "found \$<digit> in a fence"; fi
import re, sys
s = open(sys.argv[1]).read()
fences = re.findall(r'```bash\n(.*?)```', s, re.S)
sys.exit(0 if fences and not any(re.search(r'\$\{?[0-9]', f) for f in fences) else 1)
PYEOF
done

t="generator Step 2.2: zero-commit contributors still land under Omitted, without awk fields"
blk="$(fence_after "$GID" '#### Step 2.2')"
tmpd="$(mktemp -d)"; SANDBOXES+=("$tmpd")
printf 'x\n' > "$tmpd/sum.md"
loop="$(printf '%s\n' "$blk" | sed -n '/while IFS=\$.\\t. read -r row_kind feat _row_rest; do/,/done <<< "\$ft_range_out"/p')"
out="$(ft_range_out="$(printf 'contributor\talpha\tb\th\nomitted\tbeta\nomitted\tgamma')" summary_file="$tmpd/sum.md" \
       bash -c "$loop" && cat "$tmpd/sum.md")"
want="x
- beta — zero-commit finished feature; omitted from the union range.
- gamma — zero-commit finished feature; omitted from the union range."
[[ -n "$loop" && "$out" == "$want" ]] && ok "$t" || ng "$t" "loop=[$loop] out=[$out]"

# ---- Express mode diagram-free blueprint (1.19.0, DFB-001..004) ----------------
B="$REPO_ROOT/scripts/blueprints.sh"
DFB_REQ="33333333-3333-4333-8333-333333333333"

# dfb_bp <sb> <diagrams> [noprimer|nocore] — write alpha's blueprints/current/.
# <diagrams>: none (no diagrams/), empty (the ensure-current scaffold),
# mismatch (README naming another requirements-id, plus a use-case .puml),
# full (README matching requirements.md, plus a use-case .puml).
# noprimer: no primer.md. nocore: no requirements.md, config.md or primer.md.
dfb_bp() {
  local c="$1/millwright-inspector/workflow-stream/alpha/blueprints/current"
  mkdir -p "$c"
  if [[ "${3:-}" != nocore ]]; then
    cat > "$c/requirements.md" <<EOF
---
id: $DFB_REQ
todo-list-id: $UUID1
todo-item-ids: [ALP-001]
commits: []
---

# Requirements — alpha

## Goals (this cycle)

- **ALP-001** — Demo goal
  - Acceptance criteria: it works.
  - **Shipped-code impact:** none.
  - _In plain terms:_ it works.

## Non-goals (out of scope)

- Nothing else.
EOF
    printf -- '---\nid: 55555555-5555-4555-8555-555555555555\nrequirements-id: %s\n---\n\n## GIT BRANCH\n\nfeat/alpha\n' \
      "$DFB_REQ" > "$c/config.md"
    if [[ "${3:-}" != noprimer ]]; then
      printf -- '---\nid: 66666666-6666-4666-8666-666666666666\nrequirements-id: %s\nfeature: alpha\n---\n\n# Primer — alpha\n\n## Active scope\n\n- ALP-001\n' \
        "$DFB_REQ" > "$c/primer.md"
    fi
  fi
  case "$2" in
    none) ;;
    empty) mkdir -p "$c/diagrams" ;;
    mismatch|full)
      mkdir -p "$c/diagrams"
      local rid="$DFB_REQ"
      [[ "$2" == mismatch ]] && rid="77777777-7777-4777-8777-777777777777"
      printf -- '---\nrequirements-id: %s\n---\n\n# Diagrams\n\n- `use-case-demo.puml` — who uses it.\n' "$rid" \
        > "$c/diagrams/README.md"
      printf '@startuml\nactor A\n@enduml\n' > "$c/diagrams/use-case-demo.puml"
      ;;
  esac
}

# dfb_sb <express|default|auto|absent|unreadable>: a sandbox for that feature-mode.
# absent: an express-mode feature whose record lost its pinned feature-mode (an
# old record) — the live express switch must not count. unreadable: no active
# feature, so `progress.sh get` dies.
dfb_sb() {
  local sb
  case "$1" in
    absent) sb="$(mode_sb express)"; strip_pins "$sb" ;;
    unreadable) sb="$(make_sandbox)"; run_in "$sb" "$A" express-switch on >/dev/null 2>&1 ;;
    *) sb="$(mode_sb "$1")" ;;
  esac
  printf '%s' "$sb"
}

# DFB-001
t="check-current: express ignores diagrams/; other modes keep today's exit codes; nothing new printed"
got=""; noise=""
for m in express default auto absent unreadable; do
  for d in none empty mismatch full; do
    sb="$(dfb_sb "$m")"; SANDBOXES+=("$sb")
    dfb_bp "$sb" "$d"
    for flag in "" --require-primer; do
      # shellcheck disable=SC2086
      out="$(run_in "$sb" env -u CLAUDE_PLUGIN_ROOT "$B" check-current $flag alpha 2>&1)"; rc=$?
      got+="$m/$d${flag:+/p}=$rc "
      [[ -n "$out" ]] && noise+="$m/$d${flag:+/p}:[$out] "
    done
  done
done
want=""
for m in express default auto absent unreadable; do
  for d in none empty mismatch full; do
    if [[ "$m" == express || "$d" == full ]]; then r=0; else r=2; fi
    want+="$m/$d=$r $m/$d/p=$r "
  done
done
[[ "$got" == "$want" && -z "$noise" ]] && ok "$t" || ng "$t" "got $got | noise $noise"

t="check-current (express): an empty blueprint still exits 1, leftover diagram files still exit 2"
got=""
for d in none empty full; do
  sb="$(dfb_sb express)"; SANDBOXES+=("$sb")
  dfb_bp "$sb" "$d" nocore
  for flag in "" --require-primer; do
    # shellcheck disable=SC2086
    run_in "$sb" env -u CLAUDE_PLUGIN_ROOT "$B" check-current $flag alpha >/dev/null 2>&1; got+="$d${flag:+/p}=$? "
  done
done
[[ "$got" == "none=1 none/p=1 empty=1 empty/p=1 full=2 full/p=2 " ]] && ok "$t" || ng "$t" "got $got"

t="check-current (express): a missing primer still exits 2 under --require-primer, 0 without it"
sb="$(dfb_sb express)"; SANDBOXES+=("$sb")
dfb_bp "$sb" empty noprimer
run_in "$sb" env -u CLAUDE_PLUGIN_ROOT "$B" check-current alpha >/dev/null 2>&1; a=$?
run_in "$sb" env -u CLAUDE_PLUGIN_ROOT "$B" check-current --require-primer alpha >/dev/null 2>&1; b=$?
[[ "$a|$b" == "0|2" ]] && ok "$t" || ng "$t" "got $a|$b"

t="check-current (express): an invalid requirements.md or a missing config.md still exits 2"
sb="$(dfb_sb express)"; SANDBOXES+=("$sb")
dfb_bp "$sb" empty
c="$sb/millwright-inspector/workflow-stream/alpha/blueprints/current"
rm "$c/config.md"
run_in "$sb" env -u CLAUDE_PLUGIN_ROOT "$B" check-current alpha >/dev/null 2>&1; a=$?
dfb_bp "$sb" empty
printf -- '---\nid: not-a-uuid\n---\n\n# Requirements\n' > "$c/requirements.md"
run_in "$sb" env -u CLAUDE_PLUGIN_ROOT "$B" check-current alpha >/dev/null 2>&1; b=$?
[[ "$a|$b" == "2|2" ]] && ok "$t" || ng "$t" "got $a|$b"

assert_contains "mi-plan-implementation precondition: diagrams/ required only outside express" \
  commands/mi-plan-implementation.md \
  '- Stage 2 is complete: `blueprints/current/requirements.md` and `config.md` exist, and so does `diagrams/` unless `"$CLAUDE_PLUGIN_ROOT/scripts/progress.sh" get feature-mode` prints `express` (express mode draws no blueprint diagrams).'

# DFB-002
UBP=commands/mi-update-blueprint.md
t="mi-update-blueprint: the express skip opens Step 4e, before any diagram is drawn"
if in_order "$UBP" '#### Step 4e — Regenerate diagrams' '**Express mode.**' \
     'write no `diagrams/README.md`, and go straight to Step 4f' 'Generate diagrams into' '#### Step 4f'; then
  ok "$t"; else ng "$t" "express paragraph missing or misplaced"; fi
for spec in "$UBP|write no \`diagrams/README.md\`, and go straight to Step 4f" \
            "$UBP|its second sentence reads \"Review the refreshed \`requirements.md\`, \`config.md\`, and \`primer.md\`" \
            "commands/mi-apply-impact.md|its second sentence reads \"Also review \`config.md\` if you haven't.\""; do
  f="${spec%%|*}"; n="${spec#*|}"
  t="express wording in $f checks feature-mode, not is-on: $n"
  if express_block "$f" "$n"; then ok "$t"; else ng "$t" "no express block with feature-mode check"; fi
done
t="mi-update-blueprint: Step 4e still draws the README for default and auto mode"
if in_order "$UBP" '**Express mode.**' 'For any other value, continue below unchanged.' \
     'diagrams_readme="$data_root/workflow-stream/$active_feature/blueprints/current/diagrams/README.md"' '#### Step 4f'; then
  ok "$t"; else ng "$t" "default diagram step moved or changed"; fi

# DFB-004
t="mi-update-blueprint Step 6: the express wording precedes the default message, which keeps diagrams/"
if in_order "$UBP" '### Step 6 — Report' '**Express mode.**' 'For any other value, print the message below unchanged.' \
     'Review the refreshed `requirements.md`, `config.md`, `diagrams/`, and `primer.md` under `blueprints/current/`.'; then
  ok "$t"; else ng "$t" "order wrong or default message changed"; fi
assert_contains "mi-apply-impact Step 3.2: the express hand-off drops diagrams/" commands/mi-apply-impact.md \
  'and with its first paragraph ending "Review `requirements.md` and `config.md`." — express draws no blueprint diagrams'
t="mi-apply-impact Step 3.2: the express wording sits in the express paragraph, after the default message"
if in_order commands/mi-apply-impact.md '#### Step 3.2 — Hand-off message' \
     'Review `requirements.md`, `config.md`, and `diagrams/`.' '**Express mode — approval is answered.**' \
     'Review `requirements.md` and `config.md`.' '"blueprint approval" "/mi-continue" --cmd /mi-apply-impact'; then
  ok "$t"; else ng "$t" "order wrong or default message changed"; fi
t="mi-apply-impact Step 3.3: the express wording precedes the default message, which keeps diagrams/"
if in_order commands/mi-apply-impact.md '**On completion** (last item, or `stop`):' '**Express mode.**' \
     'For any other value, print the message below unchanged.' 'Also review `config.md` and `diagrams/` if you haven'"'"'t.'; then
  ok "$t"; else ng "$t" "order wrong or default message changed"; fi

# ---- Express mode auto review and completion (1.19.0, ARC-001..005) ------------
MTP=commands/mi-manual-test-plan.md
MTR=commands/mi-manual-test-run.md

# no_auto_between <file> <from> <to>: exit 0 when the text between the two markers
# has no **Auto mode.** paragraph and no is-on call (auto mode keeps that stop).
no_auto_between() {
  python3 - "$REPO_ROOT/$1" "$2" "$3" <<'PYEOF2'
import sys
s = open(sys.argv[1]).read()
a = s.find(sys.argv[2])
b = s.find(sys.argv[3], a + 1) if a >= 0 else -1
chunk = s[a:b] if a >= 0 and b > a else ''
sys.exit(0 if chunk and '**Auto mode.**' not in chunk and 'auto.sh" is-on' not in chunk else 1)
PYEOF2
}

for spec in "$MTP|the answer is \`y\` (rotate and regenerate)" \
            "$MTR|there is no review stop: do not print the hand-off below or the stop summary" \
            "$MTR|a valid exit does not stop" \
            "$MC|skip this step entirely: run no block below, print no review-stop line" \
            "$MC|\"no findings, complete\" \"y\" --cmd /mi-continue" \
            "$MC|\"all findings resolved, complete\" \"y\" --cmd /mi-continue" \
            "$MC|this is express mode's third pause point" \
            "$MR|do not run \`auto.sh approve-guard\` and do not show the prompt below: the answer is \`approve\`"; do
  f="${spec%%|*}"; n="${spec#*|}"
  t="express rule in $f checks feature-mode, not is-on: $n"
  if express_block "$f" "$n"; then ok "$t"; else ng "$t" "no express block with feature-mode check"; fi
done

# ARC-001
t="mi-manual-test-plan: express answers the stale-plan prompt y, before both forms of it"
if in_order "$MTP" '### Step 1.5' '- **No `--force`, mismatch detected' '**Express mode.**' \
     'Set `freshness_forced_regen=true` and continue as on `y`.' 'Prompt (`ft_mode=0`)' 'Prompt (`ft_mode=1`)' \
     'Default to `c` on Ctrl-D (both prompts).' '### Step 2'; then ok "$t"; else ng "$t" "express paragraph missing or misplaced"; fi
t="mi-manual-test-plan: the stale-plan answer is recorded at Step 4, after the rotation, in a later call"
if in_order "$MTP" '### Step 4' 'manual-test-plan-rotate "$active_feature"' '**Express mode.**' \
     'only once the rotation above has succeeded — in a later tool call, never in the same batch as the rotation' \
     '"stale manual test plan" "y" --cmd /mi-manual-test-plan' '### Step 5'; then ok "$t"
else ng "$t" "record missing or before the rotation"; fi
t="mi-manual-test-plan: Step 1.5 still has no auto answer, so auto mode keeps the prompt"
if no_auto_between "$MTP" '### Step 1.5' '### Step 2'; then ok "$t"; else ng "$t" "auto paragraph or is-on in Step 1.5"; fi
assert_contains "default: stale-plan prompt kept with its y/n/c replies" "$MTP" \
  'Regenerate? (y to rotate + regenerate, n to use the stale plan anyway, c to cancel.)"`'
assert_contains "default: stale-plan c answer kept" "$MTP" \
  '- On `c`: exit 0 with `progress.md` byte-identical.'

# ARC-002
t="Inspector Step 0.5: the express skip sits above the unchanged auto block"
if in_order "$MC" '### Inspector Step 0.5' 'Runs only when auto mode is on.' '**Express mode.**' \
     'leave `review-stop-shown` unset. Go straight on to Step 1.' \
     'if "$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on \' '### Inspector Step 1 '; then ok "$t"
else ng "$t" "express paragraph missing or misplaced"; fi
t="the first is-on fence in mi-continue.md is still Inspector Step 0.5's"
if python3 - "$REPO_ROOT/$MC" <<'PYEOF2'; then ok "$t"; else ng "$t" "an earlier fence opens with the is-on check"; fi
import sys
s = open(sys.argv[1]).read()
i = s.find('```bash\nif "$CLAUDE_PLUGIN_ROOT/scripts/auto.sh" is-on')
a = s.find('### Inspector Step 0.5')
b = s.find('### Inspector Step 1 ', a)
sys.exit(0 if 0 <= a < i < b else 1)
PYEOF2
t="mi-manual-test-run 4.8: express hands off to /mi-continue, above the unchanged auto stop"
if in_order "$MTR" '##### 4.7 Finalize' 'set sub-flow=none manual-test-state=complete' '##### 4.8 Hand-off message' \
     '**Express mode.**' 'leave `review-stop-shown` unset' 'invoke `/mi-continue` yourself' \
     'A Branch D re-run ends here too' '**Auto mode.**' 'review-stop-shown=true' 'This stop never auto-continues.'; then
  ok "$t"; else ng "$t" "express paragraph missing or misplaced"; fi
t="mi-manual-test-run Branch B: express hands off after the finalization write, before the stop-summary rule"
if in_order "$MTR" '### Branch B — finalization rule' 'set sub-flow=none manual-test-state=complete' \
     '**Express mode.**' 'invoke `/mi-continue` yourself, as Step 4.8 does' 'An invalid exit stops as written above.' \
     "After a valid exit, end Branch B's closing message with the stop summary line" '## Branch C'; then
  ok "$t"; else ng "$t" "express paragraph missing or misplaced"; fi

# ARC-003
t="Inspector Step 3a: express answers y even with open deferred questions; Gate 1 still runs"
if in_order "$MC" '### Inspector Step 3a' '**Express mode.**' 'even while deferred questions are open: the answer is `y`' \
     'the DTI Gate 1 check below still runs before the advance' '"no findings, complete" "y" --cmd /mi-continue' \
     '**Auto mode.**' '##### Deferred-scenario completion gate'; then ok "$t"
else ng "$t" "express paragraph missing or misplaced"; fi
t="Review-Resume Step 1: express answers y with no approve guard, above the guarded auto answer"
if in_order "$MC" '### Review-Resume Step 1' '**Express mode.**' 'do not run `auto.sh approve-guard`: the answer is `y`' \
     '"all findings resolved, complete" "y" --cmd /mi-continue' '**Auto mode.**' \
     'auto.sh" approve-guard "$active_feature"' '> "All findings have been resolved'; then ok "$t"
else ng "$t" "express paragraph missing or misplaced"; fi
t="mi-review Step 3b: express approves after the last fix, in a later call, above the guarded auto answer"
if in_order "$MR" '### Step 3b' 'Use `wontfix` instead of `fixed` if the inspector agrees to skip it.' 'never set `wontfix`' \
     '2. Address them per the rules above; commit; mark each resolved.' '**Express mode.**' \
     'in a later tool call, never in the same batch as the last fix' '"review approve" "approve" --cmd /mi-review' \
     '**Auto mode.**' '3. Tell the inspector'; then ok "$t"
else ng "$t" "express paragraph missing or misplaced"; fi
t="mi-review Step 3a gets no express rule (express always reviews in direct mode)"
if python3 - "$REPO_ROOT/$MR" <<'PYEOF2'; then ok "$t"; else ng "$t" "express text in Step 3a"; fi
import sys
s = open(sys.argv[1]).read()
a = s.find('### Step 3a')
b = s.find('### Step 3b', a)
chunk = s[a:b] if a >= 0 and b > a else ''
sys.exit(0 if chunk and 'express' not in chunk.lower() and 'feature-mode' not in chunk else 1)
PYEOF2
assert_contains "mi-review header gains the express sentence" "$MR" \
  '(Auto mode: unless auto mode is on and `auto.sh approve-guard` passes — in which case `mi-review` invokes `/mi-continue` itself — the inspector types it.) In express mode `mi-review` always invokes `/mi-continue` itself once its fixes are done, with no approve guard (Step 3b).'
assert_contains "Inspector Step 3b gains the express sentence" "$MC" \
  '`/mi-review` always hands back through `/mi-continue` itself once its fixes are done, with no approve guard (its Step 3b)'
assert_contains "mi-review Step 4 names the express hand-back" "$MR" 'In express mode Step 3b always invoked it.'

# ARC-004
assert_prompt_kept rr-open "$MC"
t="Review-Resume Step 1: the express walkthrough comes before the unchanged open-findings prompt"
if in_order "$MC" '### Review-Resume Step 1' 'If `remaining_open` is non-empty' 'Prompt the inspector:' \
     '**Express mode.**' 'prints exactly `express`' '"$CLAUDE_PLUGIN_ROOT/templates/walkthrough-format.md"' \
     'in `review.sh list-open` order, one per reply' 'A reply changes no finding' \
     "show the prompt below once, unchanged" '> "Review session ended with **N** open finding(s)' \
     '- **On `completed`**' '### Review-Resume Step 2 '; then ok "$t"
else ng "$t" "walkthrough missing or misplaced"; fi
t="Review-Resume Step 1: the open-findings prompt keeps no auto answer"
if no_auto_between "$MC" 'If `remaining_open` is non-empty' '- **On `completed`**'; then ok "$t"
else ng "$t" "auto paragraph or is-on before the open-findings prompt"; fi
t="the walkthrough's condition holds for express only — a record that never had feature-mode gets none"
sb="$(mode_sb express)"; e="$(is_express "$sb")"
sb="$(mode_sb auto)"; au="$(is_express "$sb")"
sb="$(mode_sb default)"; d="$(is_express "$sb")"
sb="$(make_sandbox)"; write_pre_211 "$sb" false true
if grep -q 'feature-mode' "$sb/$PF_REL"; then pre="key-present"
else pre="$(is_express "$sb")/$(run_in "$sb" "$P" get feature-mode 2>/dev/null)"; fi
[[ "$e|$au|$d|$pre" == "y|n|n|n/null" ]] && ok "$t" || ng "$t" "got $e|$au|$d|$pre"

assert_contains "README: express skips the stage-5 review stop" README.md \
  'There is no stage-5 review stop: the findings the tests and checks raised go straight to a `direct` fix session'
assert_contains "project doc: express does not use the approve guard" docs/millwright-inspector-project.md \
  'Express does not use `auto.sh approve-guard`'
assert_contains "project doc: pause point 3 walks the open findings" docs/millwright-inspector-project.md \
  'walks each finding of `review.sh list-open`, one per reply, using the review-finding row'

# ---- end of tests --------------------------------------------------------------
echo
echo "auto-mode: $pass passed, $fail failed"
if (( fail > 0 )); then printf '  - %s\n' "${fail_names[@]}" >&2; exit 1; fi

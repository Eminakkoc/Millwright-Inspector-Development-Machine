#!/usr/bin/env bash
# run.sh — rename-leakage lint guard.
#
# Fails the suite if any stale pre-rename token survives in the tree. This is
# the regression guard for the overseer->inspector / mo->mi rename: once the
# rename landed, any reappearance of an old token is a defect.
#
# Excluded by design:
#   docs/rename-inspector/  — the rename plan itself quotes the old names
#   CHANGELOG.md            — the breaking-change entry names the old plugin
#   tests/lint/             — this guard necessarily contains the old tokens
#   hooks/validate-on-write.sh legacy-path branch — the hook deliberately
#                             pattern-matches the old review-file name in
#                             order to hard-reject writes to it
#   docs/millwright-inspector-project.md "Hard-rejected" prose — the project
#                             doc names the legacy `overseer-review.md` path
#                             once when documenting which writes the hook
#                             rejects
#
# Each check captures output with `|| true` so a clean tree (git grep exits
# non-zero on no matches) does not itself fail the guard.

set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

EXCLUDES=(':!docs/rename-inspector/' ':!CHANGELOG.md' ':!tests/lint/')
fail=0

report() {
  # $1 = human label, $2 = captured matches
  if [[ -n "$2" ]]; then
    printf '\xe2\x9c\x97 %s\n%s\n\n' "$1" "$2" >&2
    fail=1
  else
    printf '\xe2\x9c\x93 %s\n' "$1"
  fi
}

# --- overseer -> inspector -------------------------------------------------
old="over""seer"
m=$(git grep -in "$old" -- "${EXCLUDES[@]}" \
  | grep -vE "^hooks/validate-on-write\.sh:[0-9]+:.*${old}-review\.md" \
  | grep -vE "^docs/millwright-inspector-project\.md:[0-9]+:.*legacy path.*${old}-review\.md" || true)
report "no stale '$old' references" "$m"

# --- mo-* command tokens (slash and bare) ----------------------------------
m=$(git grep -nE '(^|[^A-Za-z])mo-[a-z]' -- "${EXCLUDES[@]}" || true)
report "no stale 'mo-' command tokens" "$m"

m=$(git ls-files 'commands/mo-*.md' || true)
report "no remaining commands/mo-*.md files" "$m"

# --- MO_ env vars (CLAUDE_PLUGIN_ROOT intentionally not listed) ------------
m=$(git grep -nwE 'MO_(DATA_ROOT|PLUGIN_ROOT)' -- "${EXCLUDES[@]}" || true)
report "no stale MO_ env-var references" "$m"

# --- internal mo_ bash function/variable prefix ----------------------------
m=$(git grep -nE '(^|[^A-Za-z])mo_[a-z]' -- "${EXCLUDES[@]}" || true)
report "no stale 'mo_' bash identifiers" "$m"

# --- mo: status prefix and sync-marker -------------------------------------
m=$(git grep -nE '(^|[^A-Za-z])mo:' -- "${EXCLUDES[@]}" || true)
report "no stale 'mo:' prefix / sync-marker" "$m"

# --- capitalized self-name in prose ----------------------------------------
m=$(git grep -nE '(^|[^A-Za-z])Mo-[a-z]' -- "${EXCLUDES[@]}" || true)
report "no stale 'Mo-' prose tokens" "$m"

# --- blueprint-batch-reviewer read-only invariant (v1.4; v1.8.0 transport) --
# The agent's tools: frontmatter must be exactly [Bash] — Bash only to reach
# codex through scripts/codex-review.sh. Adding Read/Write/Edit/Grep would break
# the read-only isolation guarantee, and hooks/hooks.json must register the
# PreToolUse guard that scopes that Bash to the wrapper.
bbr="agents/blueprint-batch-reviewer.md"
bbr_tools=$(git show "HEAD:$bbr" | awk '/^tools:/{print; exit}')
bad=""
[[ "$(echo "$bbr_tools" | tr -d '[:space:]')" == "tools:[Bash]" ]] || bad="tools line is '$bbr_tools', expected 'tools: [Bash]'"
report "blueprint-batch-reviewer tools: is exactly [Bash] (no filesystem tools)" "$bad"

bad=""
git show HEAD:hooks/hooks.json | scripts/py.sh -c '
import json, sys
hooks = json.load(sys.stdin)["hooks"].get("PreToolUse", [])
ok = any(h.get("matcher") == "Bash" and any("guard-batch-reviewer.sh" in c.get("command", "") for c in h.get("hooks", [])) for h in hooks)
sys.exit(0 if ok else 1)
' || bad="hooks/hooks.json has no PreToolUse(Bash) guard-batch-reviewer.sh entry"
report "batch-reviewer Bash guard hook is registered" "$bad"

# --- no stale codex MCP transport (v1.8.0) ----------------------------------
# codex-cli 0.154.0 removed the codex MCP server entry point; the live plugin
# surface must not call the MCP tools or register the server (an `"mcp-server"`
# server arg). Prose explaining the removal is fine. History/design docs and the
# CHANGELOG are exempt — they record what earlier versions did.
m=$(git grep -nE 'mcp__(plugin_millwright-inspector-development-machine_)?codex__|"mcp-server"' -- \
      .claude-plugin agents commands scripts hooks templates README.md || true)
report "no stale codex MCP transport references" "$m"

# --- delegation contract note (v1.6.12) -------------------------------------
# Every command that spawns a sub-agent must carry the "Delegation contract"
# note under its H1 and cite §8.15. Without it an agent running the command
# hits Claude Code's "do not call the Agent tool unless the user requested it"
# default, and either stops to ask or silently does the delegated work in main
# — breaking the §8.13 main-read budget. See docs/millwright-inspector-project.md §8.15.
DELEGATING_COMMANDS=(
  mi-run mi-continue mi-apply-impact mi-generate-implementation-diagrams
  mi-review mi-complete-workflow mi-analyze-review mi-sidequest
  mi-blueprint-review mi-blueprint-review-item mi-blueprint-review-consistency
  mi-conventions-review mi-scriptorium
)
missing=""
for c in "${DELEGATING_COMMANDS[@]}"; do
  f="commands/$c.md"
  [[ -f "$f" ]] || { missing="${missing}${f} (file absent) "; continue; }
  grep -qF '**Delegation contract.**' "$f" || missing="${missing}${f} (no note) "
  grep -qF '§8.15' "$f" || missing="${missing}${f} (no §8.15 citation) "
done
report "every delegating command carries the Delegation contract note" "$missing"

# Reverse drift net: a command that names a subagent_type but is not on the
# list above is a new delegation site that never got the note.
untracked=""
while IFS= read -r f; do
  base="$(basename "$f" .md)"
  for c in "${DELEGATING_COMMANDS[@]}"; do
    [[ "$base" == "$c" ]] && { base=""; break; }
  done
  [[ -n "$base" ]] && untracked="${untracked}${f} "
done < <(git grep -l 'subagent_type' -- 'commands/*.md' || true)
report "no delegating command missing from the DELEGATING_COMMANDS list" "$untracked"

# Nested delegation (v1.8.1): a command that auto-fires another mi-* command
# (a `/mi-*` line inside a fenced block) must name that command's sub-agents in
# its own Delegation contract note. Otherwise the outer note's "never spawn a
# sub-agent this command does not name" reads as forbidding them, and the run
# stops before the inner command's delegation step. See §8.15 "Nested commands".
nested_delegation_gaps() {
scripts/py.sh - <<'PYEOF'
import os, re, glob
agents = {os.path.basename(p)[:-3] for p in glob.glob("agents/*.md")}

def contract(path):
    try:
        for line in open(path):
            if line.startswith("**Delegation contract.**"):
                return line
    except OSError:
        pass
    return ""

def named(line):
    part = line.split("Sub-agents:", 1)[1] if "Sub-agents:" in line else ""
    return {a for a in re.findall(r"`([a-z0-9-]+)`", part) if a in agents}

out = []
for path in sorted(glob.glob("commands/*.md")):
    fenced, fired = False, set()
    for line in open(path):
        if line.lstrip().startswith("```"):
            fenced = not fenced
        elif fenced:
            mm = re.match(r"\s*/(mi-[a-z-]+)(\s|$)", line)
            if mm:
                fired.add(mm.group(1))
    own = contract(path)
    if not own:
        continue  # no contract: its /mi-* lines are next-step hints for the inspector (mi-init)
    me = os.path.basename(path)[:-3]
    for cmd in sorted(fired - {me}):
        missing = sorted(named(contract(f"commands/{cmd}.md")) - set(re.findall(r"`([a-z0-9-]+)`", own)))
        if missing:
            out.append(f"{path}: auto-fires /{cmd} but its contract does not name {', '.join(missing)}")
print("\n".join(out))
PYEOF
}
m="$(nested_delegation_gaps)"
report "auto-firing commands name the auto-fired command's sub-agents" "$m"

# The note points at §8.15 — it must exist.
m=""
grep -qF '### 8.15 Delegation is part of the command contract' \
  docs/millwright-inspector-project.md || m="§8.15 missing from the project doc"
report "project doc defines §8.15 (delegation contract)" "$m"

# Every docs/*.md path the shipped files cite must exist. 10367fe folded seven
# plans into the project doc and left ~57 pointers to them dangling, so a
# command sent its reader to a file that was not there. Backticked paths may
# contain spaces; bare paths may not.
dangling_doc_refs() {
  python3 - <<'PYEOF'
import os, re, subprocess
files = subprocess.run(
    ["git", "ls-files", "commands", "agents", "templates", "scripts", "schemas", "hooks",
     "README.md", "docs/sub-agent-return-contract.md"],
    capture_output=True, text=True, check=True).stdout.split()
ticked = re.compile(r"`(docs/[^`\n]+?\.md)")
bare = re.compile(r"(?<![\w/`])(docs/[A-Za-z0-9_./-]+\.md)")
out = []
for path in files:
    try:
        text = open(path, encoding="utf-8").read()
    except (UnicodeDecodeError, IsADirectoryError):
        continue
    for n, line in enumerate(text.split("\n"), 1):
        for ref in set(ticked.findall(line)) | set(bare.findall(line)):
            if "*" not in ref and not os.path.isfile(ref):  # a glob names no one file
                out.append(f"{path}:{n}: {ref}")
print("\n".join(out))
PYEOF
}
m="$(dangling_doc_refs)"
report "every docs/*.md path cited by shipped files exists" "$m"

echo
if [[ "$fail" -ne 0 ]]; then
  echo "rename lint guard FAILED — rename the tokens above to the inspector/mi names" >&2
  exit 1
fi
echo "rename lint guard passed"

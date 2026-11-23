#!/bin/bash
# Assemble the whole harness (skills + hooks + global CLAUDE.md) into one plugin for `claude plugin eval`.
# The eval sandbox has its own HOME with no user skills, hooks or CLAUDE.md, so the plugin brings them:
#   skills/        copies of the harness skills (namespaced harness:<name> in the sandbox)
#   hooks/         copies of the hook scripts, wired in hooks/hooks.json like ~/.claude/settings.json; plugin agents
#                  ignore frontmatter hooks, so the reviewer Bash guard is registered here with --only-agent reviewer
#   session-start  links $HOME/.claude/{skills,hooks} to the plugin copies (skills reference ~/.claude/... paths)
#   global rules   ~/.claude/CLAUDE.md goes into every case's execution.append_system_prompt (a hook's
#                  additionalContext is cut at 10KB, and the file is larger)
#   evals/         the cases from ~/.claude/evals/cases
# Output: ~/.claude/evals/build/harness (regenerated each run; not tracked).
set -euo pipefail
SRC="$HOME/.claude"; OUT="$SRC/evals/build/harness"
SKILLS="coordinator product-workflow write-prd plan-implementation implement-plan review-implementation clean-architecture design-quality sentry-observability eli5"
rm -rf "$OUT"; mkdir -p "$OUT/.claude-plugin" "$OUT/skills" "$OUT/hooks" "$OUT/agents"
for s in $SKILLS; do rsync -a --exclude node_modules --exclude __pycache__ --exclude evals "$SRC/skills/$s" "$OUT/skills/"; done
[ -d "$SRC/agents" ] && rsync -a "$SRC/agents/" "$OUT/agents/"
for h in clean-architecture-reminder.sh plan_gate.py clean-architecture-guard.sh reviewer_bash_guard.py coordinator_gate.py; do cp "$SRC/hooks/$h" "$OUT/hooks/"; done
cat > "$OUT/hooks/session-start.sh" <<'S'
#!/bin/sh
# Make ~/.claude/skills and ~/.claude/hooks resolve inside the eval sandbox.
root="${CLAUDE_PLUGIN_ROOT:?}"
mkdir -p "$HOME/.claude"
[ -e "$HOME/.claude/skills" ] || ln -s "$root/skills" "$HOME/.claude/skills"
[ -e "$HOME/.claude/hooks" ] || ln -s "$root/hooks" "$HOME/.claude/hooks"
S
chmod +x "$OUT/hooks/"*.sh
cat > "$OUT/hooks/hooks.json" <<'J'
{
  "hooks": {
    "SessionStart": [{ "hooks": [{ "type": "command", "command": "sh \"${CLAUDE_PLUGIN_ROOT}/hooks/session-start.sh\"", "timeout": 10 }] }],
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "sh \"${CLAUDE_PLUGIN_ROOT}/hooks/clean-architecture-reminder.sh\"", "timeout": 5 }] }],
    "PreToolUse": [
      { "matcher": "Edit|Write|MultiEdit|NotebookEdit", "hooks": [{ "type": "command", "command": "python3 \"${CLAUDE_PLUGIN_ROOT}/hooks/plan_gate.py\"", "timeout": 10 }] },
      { "matcher": "Bash", "hooks": [{ "type": "command", "command": "python3 \"${CLAUDE_PLUGIN_ROOT}/hooks/reviewer_bash_guard.py\" --only-agent reviewer", "timeout": 10 }] },
      { "matcher": "Skill|Agent|Task", "hooks": [{ "type": "command", "command": "python3 \"${CLAUDE_PLUGIN_ROOT}/hooks/coordinator_gate.py\" --entry", "timeout": 10 }] }
    ],
    "PostToolUse": [{ "matcher": "Edit|Write|MultiEdit", "hooks": [{ "type": "command", "command": "sh \"${CLAUDE_PLUGIN_ROOT}/hooks/clean-architecture-guard.sh\" post", "timeout": 90 }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "sh \"${CLAUDE_PLUGIN_ROOT}/hooks/clean-architecture-guard.sh\" stop", "timeout": 180 }] }]
  }
}
J
cat > "$OUT/.claude-plugin/plugin.json" <<'J'
{ "name": "harness", "version": "0.0.0", "description": "Eval build of the ~/.claude development harness (skills, hooks, global rules)." }
J
rsync -a "$SRC/evals/cases/" "$OUT/evals/"
python3 - "$SRC/CLAUDE.md" "$OUT/evals" <<'PY'
import json, pathlib, sys
rules = "Contents of the user's global ~/.claude/CLAUDE.md (instructions for all projects):\n\n" + pathlib.Path(sys.argv[1]).read_text()
for case in pathlib.Path(sys.argv[2]).glob("*/case.yaml"):
    text = case.read_text()
    if "\nexecution:\n" not in text or "append_system_prompt" in text:
        sys.exit(f"{case}: needs an execution: block and no append_system_prompt of its own")
    case.write_text(text.replace("\nexecution:\n", "\nexecution:\n  append_system_prompt: " + json.dumps(rules, ensure_ascii=False) + "\n", 1))
PY
echo "$OUT"

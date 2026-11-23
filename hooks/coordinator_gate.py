#!/usr/bin/env python3
"""PreToolUse guards that keep development work behind the coordinator skill.

--entry  (wired in settings.json for Skill and Agent calls; plan_gate.py asks the same question for source edits)
    Development work starts with the coordinator: until this session has invoked the coordinator skill, the main
    session may not invoke product-workflow, start a harness worker (architect, designer, implementer, reviewer),
    or make a planned source edit. The call is denied with an instruction to invoke the coordinator, which then asks
    the user how to proceed (light lane, full procedure, or without the coordinator).

default  (wired from the coordinator skill's frontmatter, so it runs only in sessions that use the coordinator)
    The assignment table goes on screen before the first worker starts. When no assignment table (a Markdown table
    whose header row has the column 등급) was written after the latest coordinator invocation, the worker call is
    denied once with a reminder; the next call is allowed, table or not.

Neither guard can lock a session. The entry guard stops denying after MAX_ENTRY_DENIALS in a session, steps aside
when the user creates ~/.claude/coordinator-gate.off, and both fail open when the transcript cannot be read.
A worker's own calls (hook input carries agent_id or agent_type) are never gated. Python 3 standard library only.
"""
import json
import os
from pathlib import Path
import re
import sys

WORKERS = {"architect", "designer", "implementer", "reviewer"}
GATED_SKILLS = {"product-workflow"}
MAX_ENTRY_DENIALS = 3
TABLE_HEADER = re.compile(r"^[ \t]*\|[^\n]*등급[^\n]*\|[ \t]*$", re.M)
SKILL_BODY = re.compile(r"Base directory for this skill:[^\n]*/coordinator\s")  # how an invoked skill enters the transcript
OFF_SWITCH = Path.home() / ".claude" / "coordinator-gate.off"
ENTRY_REASON = (
    "Coordinator gate: development work starts with the coordinator skill, and this session has not invoked it "
    "({}). Invoke the coordinator skill now (Skill tool, skill \"coordinator\") and follow it: it settles how to "
    "proceed with the user (light lane, full procedure, or without the coordinator) and then runs product-workflow "
    "itself. Questions, explanations and small fixes do not need it. Only the user can switch this gate off, by "
    "creating ~/.claude/coordinator-gate.off.")


def texts(content):
    if isinstance(content, str):
        return [content]
    return [b.get("text", "") for b in content or [] if isinstance(b, dict) and b.get("type") == "text"]


def scan(transcript):
    """(key of the latest coordinator invocation or None, whether an assignment table was written after it)."""
    invoked, shown = None, False
    with open(transcript, encoding="utf-8", errors="replace") as rows:
        for number, line in enumerate(rows):
            # Transcripts grow to hundreds of megabytes; parse only the rows that can matter.
            if "Base directory for this skill" not in line and "등급" not in line and "\\ub4f1\\uae09" not in line:
                continue
            try:
                row = json.loads(line)
            except ValueError:
                continue
            if not isinstance(row, dict) or row.get("isSidechain") or not isinstance(row.get("message"), dict):
                continue
            content = row["message"].get("content")
            if row.get("type") == "user" and any(SKILL_BODY.search(text) for text in texts(content)):
                invoked, shown = str(row.get("uuid") or number), False
            elif row.get("type") == "assistant" and invoked and any(TABLE_HEADER.search(text) for text in texts(content)):
                shown = True
    return invoked, shown


def state_file(data, suffix):
    session = re.sub(r"[^A-Za-z0-9_-]", "", str(data.get("session_id") or "")) or "unknown"
    return Path(os.environ.get("TMPDIR", "/tmp")) / "claude-clean-architecture" / (session + suffix)


def is_worker_call(data):
    return bool(data.get("agent_id") or data.get("agent_type"))


def missing(data):
    """True when this is the main session and it has not invoked the coordinator skill (and the guard is on)."""
    transcript = data.get("transcript_path")
    if is_worker_call(data) or OFF_SWITCH.exists() or not transcript or not os.path.isfile(transcript):
        return False
    seen = state_file(data, ".coordinator-seen")  # once invoked, a session stays a coordinator session
    if seen.exists():
        return False
    if scan(transcript)[0] is None:
        return True
    try:
        seen.parent.mkdir(parents=True, exist_ok=True)
        seen.write_text("1", encoding="utf-8")
    except OSError:
        pass
    return False


def entry_reason(data, what):
    """Why the main session may not do `what` yet (the coordinator has not been invoked), or None when it may."""
    if not missing(data):
        return None
    state = state_file(data, ".coordinator-entry")
    try:
        denied = int(state.read_text(encoding="utf-8").strip() or 0) if state.exists() else 0
        if denied >= MAX_ENTRY_DENIALS:
            return None  # the transcript may be unreadable to this guard; do not hold the session forever
        state.parent.mkdir(parents=True, exist_ok=True)
        state.write_text(str(denied + 1), encoding="utf-8")
    except (OSError, ValueError):
        return None
    return ENTRY_REASON.format(what)


def deny(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                             "permissionDecisionReason": reason}}, ensure_ascii=False))


def entry_guard(data):
    tool, inp = data.get("tool_name"), data.get("tool_input") or {}
    if tool == "Skill":
        name = str(inp.get("skill") or "").split(":")[-1]
        what = "product-workflow was invoked directly" if name in GATED_SKILLS else None
    elif tool in ("Agent", "Task"):
        name = str(inp.get("subagent_type") or "").split(":")[-1]
        what = "the {} worker was started without it".format(name) if name in WORKERS else None
    else:
        what = None
    reason = entry_reason(data, what) if what else None
    if reason:
        deny(reason)


def table_guard(data):
    if data.get("tool_name") not in ("Agent", "Task") or is_worker_call(data):
        return
    worker = str((data.get("tool_input") or {}).get("subagent_type") or "").split(":")[-1]
    transcript = data.get("transcript_path")
    if worker not in WORKERS or not transcript or not os.path.isfile(transcript):
        return
    invoked, shown = scan(transcript)
    if invoked is None or shown:
        return
    state = state_file(data, ".coordinator-gate")
    try:
        reminded = state.read_text(encoding="utf-8").split() if state.exists() else []
        if invoked in reminded:
            return
        state.parent.mkdir(parents=True, exist_ok=True)
        state.write_text("\n".join(reminded + [invoked]) + "\n", encoding="utf-8")
    except OSError:
        return  # cannot remember the reminder, so do not risk repeating it forever
    deny("Coordinator: show the assignment table to the user before starting a worker (coordinator skill, section 7). "
         "Write it as text in your reply now: one line with the lane and scope, then a Markdown table with the columns "
         "작업 | 등급 | 맡는 쪽 | 모델·추론 강도 | 기본값과 다르면 이유. Then start the worker again; do not wait "
         "for approval. This reminder is given once per request.")


def main():
    data = json.loads(sys.stdin.read() or "{}")
    if "--entry" in sys.argv:
        entry_guard(data)
    else:
        table_guard(data)


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:  # fail open, but say so
        print(json.dumps({"systemMessage": "coordinator gate error (call allowed): {}".format(exc)}))
    sys.exit(0)

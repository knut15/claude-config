#!/usr/bin/env python3
"""PreToolUse guard for the coordinator: the assignment table goes on screen before the first worker starts.

Wired from the coordinator skill's frontmatter, so it only runs in sessions that use the coordinator. When the main
session starts one of the harness workers (architect, designer, implementer, reviewer) and the transcript holds no
assignment table written after the latest coordinator invocation, the call is denied once with a reminder.
An assignment table is a Markdown table whose header row has the column 등급.

This is a nudge, not a lock: after one reminder per coordinator invocation the next worker call is allowed whether
or not a table appeared, so a transcript the guard cannot read never stalls the work.
Python 3 standard library only. Fails open on internal errors, like plan_gate.py.
"""
import json
import os
from pathlib import Path
import re
import sys

WORKERS = {"architect", "designer", "implementer", "reviewer"}
TABLE_HEADER = re.compile(r"^[ \t]*\|[^\n]*등급[^\n]*\|[ \t]*$", re.M)
SKILL_BODY = re.compile(r"Base directory for this skill:[^\n]*/coordinator\s")  # how an invoked skill enters the transcript


def texts(content):
    if isinstance(content, str):
        return [content]
    return [b.get("text", "") for b in content or [] if isinstance(b, dict) and b.get("type") == "text"]


def scan(transcript):
    """(key of the latest coordinator invocation or None, whether an assignment table was written after it)."""
    invoked, shown = None, False
    with open(transcript, encoding="utf-8", errors="replace") as rows:
        for number, line in enumerate(rows):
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


def main():
    data = json.loads(sys.stdin.read() or "{}")
    if data.get("tool_name") != "Agent" or data.get("agent_id"):  # a worker's own call is not the coordinator's
        return
    worker = str((data.get("tool_input") or {}).get("subagent_type") or "").split(":")[-1]
    transcript = data.get("transcript_path")
    if worker not in WORKERS or not transcript or not os.path.isfile(transcript):
        return
    invoked, shown = scan(transcript)
    if invoked is None or shown:
        return
    session = re.sub(r"[^A-Za-z0-9_-]", "", str(data.get("session_id") or "")) or "unknown"
    state = Path(os.environ.get("TMPDIR", "/tmp")) / "claude-clean-architecture" / (session + ".coordinator-gate")
    try:
        reminded = state.read_text(encoding="utf-8").split() if state.exists() else []
        if invoked in reminded:
            return
        state.parent.mkdir(parents=True, exist_ok=True)
        state.write_text("\n".join(reminded + [invoked]) + "\n", encoding="utf-8")
    except OSError:
        return  # cannot remember the reminder, so do not risk repeating it forever
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse", "permissionDecision": "deny",
        "permissionDecisionReason": (
            "Coordinator: show the assignment table to the user before starting a worker (coordinator skill, section 7). "
            "Write it as text in your reply now: one line with the lane and scope, then a Markdown table with the columns "
            "작업 | 등급 | 맡는 쪽 | 모델·추론 강도 | 기본값과 다르면 이유. Then start the worker again; do not wait "
            "for approval. This reminder is given once per request.")}}, ensure_ascii=False))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:  # fail open, but say so
        print(json.dumps({"systemMessage": "coordinator gate error (worker allowed): {}".format(exc)}))
    sys.exit(0)

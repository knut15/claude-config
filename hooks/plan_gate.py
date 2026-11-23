#!/usr/bin/env python3
"""PreToolUse plan gate: in an application repository, source-code edits need an active plan.

Allowed without a plan:
  - non-source files (docs, PRD, plans, Markdown, JSON config, ...) and files outside an app repository;
  - a small fix: in a git repository, uncommitted source changes stay within SMALL_LINES changed lines
    across SMALL_FILES files after this edit, and the edit does not create a new source file.
Otherwise an execution record (implement-plan execution.py) under the repository must have a task in_progress
and its plan must be unchanged since the last sync. In a linked git worktree (team-mode implementers), records in
the main checkout count too, because the lead keeps them there.
Only the user can switch the gate off for a repository by creating <repo>/.claude/plan-gate.off.
Python 3 standard library only. Fails open on internal errors so a gate bug never locks the session.
"""
import difflib
import json
import os
from pathlib import Path
import hashlib
import subprocess
import sys

SMALL_LINES = 30
SMALL_FILES = 3
MANIFESTS = ("package.json", "pyproject.toml", "go.mod", "Cargo.toml", "pom.xml", "build.gradle", "build.gradle.kts",
             "Gemfile", "composer.json", "pubspec.yaml", "Package.swift")
SOURCE_EXT = {".ts", ".tsx", ".mts", ".cts", ".js", ".jsx", ".mjs", ".cjs", ".vue", ".svelte", ".astro",
              ".py", ".go", ".rs", ".java", ".kt", ".kts", ".swift", ".m", ".mm", ".rb", ".php", ".dart",
              ".css", ".scss", ".less", ".sql", ".graphql", ".prisma"}
SKIP_DIRS = {".git", "node_modules", ".venv", "venv", "dist", "build", ".next", ".expo", "Pods", "target", ".turbo", ".cache"}
EXEMPT_TOP = {"docs", ".claude", ".github", ".vscode"}
HOME = Path.home().resolve()


def emit_deny(reason):
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
                                             "permissionDecisionReason": reason}}))
    sys.exit(0)


def app_root(path):
    d = path.parent
    while d != d.parent and d != HOME:
        if d == HOME / ".claude" or HOME / ".claude" in d.parents:
            return None
        if any((d / m).is_file() for m in MANIFESTS):
            return d
        d = d.parent
    return None


def is_source(path, root):
    rel = path.relative_to(root)
    if rel.parts and (rel.parts[0] in EXEMPT_TOP or any(p in SKIP_DIRS for p in rel.parts)):
        return False
    return path.suffix.lower() in SOURCE_EXT


def active_plan(root):
    """(True, record) when a record has a task in_progress and an unchanged plan; else (False, reason)."""
    found = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        if Path(dirpath).name == ".claude":  # .claude/worktrees/* are other checkouts; their record copies never count
            dirnames[:] = [d for d in dirnames if d != "worktrees"]
        if len(Path(dirpath).relative_to(root).parts) > 6:
            dirnames[:] = []
        found += [Path(dirpath) / f for f in filenames if f.endswith(".execution.json")]
    reasons = []
    for rec in found:
        try:
            data = json.loads(rec.read_text(encoding="utf-8"))
            manifest = (rec.parent / data["plan"]["manifest"]).resolve()
            if hashlib.sha256(manifest.read_bytes()).hexdigest() != data["plan"]["sha256"]:
                reasons.append("{}: plan changed since last sync (re-validate, then execution.py sync)".format(rec.relative_to(root)))
                continue
            running = [t for t, r in data["tasks"].items() if r.get("status") == "in_progress"]
            if running:
                return True, "{} ({})".format(rec.relative_to(root), ", ".join(running))
            reasons.append("{}: no task is in_progress (execution.py status <record> <TASK> in_progress)".format(rec.relative_to(root)))
        except (OSError, ValueError, KeyError, TypeError) as exc:
            reasons.append("{}: unreadable ({})".format(rec.relative_to(root), exc))
    return False, "; ".join(reasons) if reasons else "no execution record (*.execution.json) in this repository"


def main_checkout_root(root):
    """For a linked git worktree (team-mode implementer), the same app root inside the main checkout; else None."""
    out = subprocess.run(["git", "-C", str(root), "rev-parse", "--git-common-dir", "--show-toplevel"],
                         capture_output=True, text=True)
    if out.returncode != 0:
        return None
    common, top = out.stdout.splitlines()[:2]
    common, top = (Path(root) / common).resolve(), Path(top).resolve()
    if common.name != ".git" or common.parent == top:
        return None
    main = common.parent / Path(root).resolve().relative_to(top)
    return main if main.is_dir() else None


def edit_lines(tool, inp, path):
    """Changed-line estimate for this edit."""
    if tool == "Write":
        new = (inp.get("content") or "").splitlines()
        old = path.read_text(encoding="utf-8", errors="replace").splitlines() if path.is_file() else []
        return sum(1 for line in difflib.unified_diff(old, new, lineterm="", n=0)
                   if line[:1] in "+-" and not line.startswith(("+++", "---")))
    edits = inp.get("edits") if tool == "MultiEdit" else [inp]
    total = 0
    for e in edits or []:
        old, new = (e.get("old_string") or "").splitlines(), (e.get("new_string") or "").splitlines()
        total += sum(1 for line in difflib.unified_diff(old, new, lineterm="", n=0)
                     if line[:1] in "+-" and not line.startswith(("+++", "---")))
    return total


def git_changes(root, path):
    """(lines, files) of uncommitted tracked source changes excluding `path`; None outside git."""
    top = subprocess.run(["git", "-C", str(root), "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if top.returncode != 0:
        return None
    top = Path(top.stdout.strip()).resolve()
    out = subprocess.run(["git", "-C", str(top), "diff", "HEAD", "--numstat", "--", str(root)], capture_output=True, text=True)
    if out.returncode != 0:  # no HEAD yet: nothing is "small" in a brand-new repository
        return None
    lines, files = 0, set()
    for row in out.stdout.splitlines():
        parts = row.split("\t")
        if len(parts) != 3:
            continue
        f = (top / parts[2]).resolve()
        if f == path or not f.is_relative_to(root) or not is_source(f, root):
            continue
        lines += (int(parts[0]) if parts[0].isdigit() else 50) + (int(parts[1]) if parts[1].isdigit() else 50)
        files.add(f)
    tracked = subprocess.run(["git", "-C", str(top), "ls-files", "--error-unmatch", str(path)], capture_output=True)
    if tracked.returncode == 0:
        own = subprocess.run(["git", "-C", str(top), "diff", "HEAD", "--numstat", "--", str(path)], capture_output=True, text=True)
        for row in own.stdout.splitlines():
            parts = row.split("\t")
            if len(parts) == 3:
                lines += (int(parts[0]) if parts[0].isdigit() else 50) + (int(parts[1]) if parts[1].isdigit() else 50)
    return lines, files, tracked.returncode == 0


def coordinator(check, data):
    """Ask coordinator_gate.py (same folder) about the main session: `missing` -> bool, `reason` -> text or None.

    Planned work in the main session goes through the coordinator skill. The guard is optional: without the file
    the plan gate works as before.
    """
    try:
        import coordinator_gate
    except Exception:
        return None
    if check == "missing":
        return coordinator_gate.missing(data)
    return coordinator_gate.entry_reason(data, "a planned source edit was made without it")


def main():
    data = json.loads(sys.stdin.read() or "{}")
    tool = data.get("tool_name", "")
    inp = data.get("tool_input") or {}
    raw = inp.get("file_path") or inp.get("notebook_path")
    if not raw:
        return
    cwd = data.get("cwd") or os.getcwd()
    path = Path(raw if os.path.isabs(raw) else os.path.join(cwd, raw)).resolve()
    if path.parent.name == ".claude" and path.name in ("plan-gate.off", "coordinator-gate.off"):
        emit_deny("{} is the user's switch; Claude must not create or edit it. Ask the user instead.".format(path.name))
    root = app_root(path)
    if root is None or not is_source(path, root):
        return
    if (root / ".claude" / "plan-gate.off").exists():
        return
    ok, detail = active_plan(root)
    main_root = main_checkout_root(root)
    if not ok and main_root is not None:  # worktree: the lead keeps execution records in the main checkout
        ok, main_detail = active_plan(main_root)
        if ok:
            return
        detail += "; main checkout {}: {}".format(main_root, main_detail)
    elif ok and (main_root is not None or not coordinator("missing", data)):
        return  # a worker's worktree, or a main session that went through the coordinator
    # No active plan, or an active plan in a main session that has not invoked the coordinator: only a small fix passes.
    this = edit_lines(tool, inp, path)
    git = git_changes(root, path)
    if git is not None:
        lines, files, tracked = git
        total_lines, total_files = lines + this, len(files) + 1
        if tracked and total_lines <= SMALL_LINES and total_files <= SMALL_FILES:
            return
        size = "{} changed lines across {} source files{}".format(
            total_lines, total_files, "" if tracked else ", new/untracked file")
    else:
        size = "not a git repository with a commit, so small-fix size cannot be measured"
    if ok:  # the plan is active; what is missing is the coordinator
        reason = coordinator("reason", data)
        if reason:
            emit_deny(reason)
        return
    emit_deny(
        "Plan gate: {} needs an active plan before this edit ({}; small-fix limit {} lines / {} files on tracked files). "
        "Active plan check: {}. Start with the coordinator skill, which follows product-workflow: size the feature (large -> write-prd; small -> a short brief with REQ/AC "
        "in docs/prd/), plan with plan-implementation (version 3 tasks[].checks) and validate it, run execution.py init, "
        "set the task you are implementing to in_progress, then edit. Docs, PRD and plan files are editable now. "
        "Do not split the change to stay under the limit or edit code through shell commands; if the user wants no plan, "
        "they can create {}/.claude/plan-gate.off themselves.".format(
            path.relative_to(root), size, SMALL_LINES, SMALL_FILES, detail, root))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:  # fail open, but say so
        print(json.dumps({"systemMessage": "plan gate error (edit allowed): {}".format(exc)}))
    sys.exit(0)

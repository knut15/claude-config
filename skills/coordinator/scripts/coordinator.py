#!/usr/bin/env python3
"""Coordinator helper: the grade table and the Codex runner.

  table  [--root DIR]                               print the grade table in use
  pick   (--grade G | --work W) [--engine E] [--root DIR]
                                                    the (engine, model, effort) for a grade, as JSON
  check  [--root DIR]                               validate the grade table; report whether Codex can be used
  codex  --mode read|write --brief FILE --out FILE [--repo DIR]
         (--grade G | --work W | --model M --effort E)
         [--task ID] [--prepare CMD] [--commit-message MSG] [--timeout SEC]
                                                    run one Codex worker and collect its result, as JSON

The grade table is grades.json next to this skill; a project can override it with <root>/.claude/grades.json.
The first candidate of a grade is its default; --engine picks the first candidate of that code agent.

Codex workers do not run under Claude Code's hooks (plan gate, architecture and design checks), so `codex` keeps them
boxed in instead: `read` runs in the repository with a read-only sandbox; `write` runs in a fresh git worktree under
<repo>/.claude/worktrees/ with a workspace-write sandbox and commits the result on its own branch. Merging, checking
the diff against the task's `touches`, and recording evidence stay with the coordinator. Python 3 standard library only.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

GRADES = ("A", "B", "C", "D")
ENGINES = ("claude", "codex")
CLAUDE_MODELS = ("fable", "opus", "sonnet", "haiku")  # an Agent call takes a model alias, not a full model id
EFFORTS = {"claude": ("low", "medium", "high", "xhigh", "max"), "codex": ("low", "medium", "high", "xhigh", "max", "ultra")}
DEFAULT_TABLE = Path(__file__).resolve().parents[1] / "grades.json"
DEFAULT_TIMEOUT = 3600


def table_path(root):
    override = Path(root or ".").resolve() / ".claude" / "grades.json"
    return override if override.is_file() else DEFAULT_TABLE


def load_table(root):
    path = table_path(root)
    try:
        return path, json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        sys.exit("Cannot read the grade table {}: {}".format(path, exc))


def codex_models():
    """{model slug: supported efforts} from the Codex CLI's model cache, or None when it cannot be read."""
    cache = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex") / "models_cache.json"
    try:
        models = json.loads(cache.read_text(encoding="utf-8")).get("models", [])
    except (OSError, ValueError, AttributeError):
        return None
    found = {}
    for model in models:
        if isinstance(model, dict) and model.get("slug"):
            levels = model.get("supported_reasoning_levels") or []
            found[model["slug"]] = [level.get("effort") if isinstance(level, dict) else level for level in levels]
    return found or None


def problems(table):
    errors, warnings = [], []
    grades = table.get("grades") if isinstance(table, dict) else None
    if not isinstance(grades, dict):
        return ["grades must be an object with A, B, C and D"], warnings
    known = codex_models()
    if known is None:
        warnings.append("Codex model cache not readable: Codex model names were not checked")
    for grade in GRADES:
        candidates = (grades.get(grade) or {}).get("candidates")
        if not isinstance(candidates, list) or not candidates:
            errors.append("grade {} needs at least one candidate".format(grade))
            continue
        for index, candidate in enumerate(candidates):
            label = "grade {} candidate {}".format(grade, index + 1)
            if not isinstance(candidate, dict) or set(candidate) != {"engine", "model", "effort"}:
                errors.append(label + " must have exactly engine, model and effort")
                continue
            engine, model, effort = candidate["engine"], candidate["model"], candidate["effort"]
            if engine not in ENGINES:
                errors.append("{}: engine must be claude or codex, not {}".format(label, engine))
                continue
            if effort not in EFFORTS[engine]:
                errors.append("{}: effort {} is not one of {}".format(label, effort, ", ".join(EFFORTS[engine])))
            if engine == "claude" and model not in CLAUDE_MODELS:
                errors.append("{}: Claude model must be an alias ({}), not {}".format(label, ", ".join(CLAUDE_MODELS), model))
            if engine == "codex" and known is not None:
                if model not in known:
                    errors.append("{}: Codex has no model {}".format(label, model))
                elif known[model] and effort not in known[model]:
                    errors.append("{}: Codex model {} does not support effort {}".format(label, model, effort))
    for extra in sorted(set(grades) - set(GRADES)):
        errors.append("unknown grade: " + extra)
    work = table.get("work", {})
    if not isinstance(work, dict):
        errors.append("work must be an object")
    else:
        for name, entry in work.items():
            if not isinstance(entry, dict) or entry.get("grade") not in GRADES:
                errors.append("work {} must name a grade A-D".format(name))
    return errors, warnings


def pick(table, grade=None, work=None, engine=None):
    if work:
        entry = table.get("work", {}).get(work)
        if not entry:
            sys.exit("Unknown kind of work: {} (known: {})".format(work, ", ".join(sorted(table.get("work", {})))))
        grade = entry["grade"]
    if grade not in GRADES:
        sys.exit("Grade must be one of " + ", ".join(GRADES))
    candidates = table["grades"][grade]["candidates"]
    wanted = [c for c in candidates if engine in (None, c["engine"])]
    if not wanted:
        sys.exit("Grade {} has no {} candidate".format(grade, engine))
    return dict(wanted[0], grade=grade)


def cmd_table(args):
    path, table = load_table(args.root)
    print("등급표: {}".format(path))
    for grade in GRADES:
        entry = table["grades"][grade]
        print("{}  {}".format(grade, entry.get("when", "")))
        for index, c in enumerate(entry["candidates"]):
            print("     {} {:<7} {:<16} {}".format("*" if index == 0 else " ", c["engine"], c["model"], c["effort"]))
    print("작업별 기본 등급: " + ", ".join("{}={}".format(name, entry["grade"]) for name, entry in table.get("work", {}).items()))
    return 0


def cmd_pick(args):
    path, table = load_table(args.root)
    errors, _ = problems(table)
    if errors:
        sys.exit("The grade table is invalid; run check: " + "; ".join(errors))
    print(json.dumps(dict(pick(table, args.grade, args.work, args.engine), table=str(path)), ensure_ascii=False))
    return 0


def cmd_check(args):
    path, table = load_table(args.root)
    errors, warnings = problems(table)
    print(json.dumps({"valid": not errors, "table": str(path), "errors": errors, "warnings": warnings,
                      "codex_available": bool(shutil.which("codex"))}, ensure_ascii=False, indent=2))
    return 0 if not errors else 1


def git(cwd, *args):
    return subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, check=False)


def cmd_codex(args):
    binary = shutil.which("codex")
    if not binary:
        print("Codex CLI not found on PATH; give this work to a Claude worker instead.", file=sys.stderr)
        return 3
    if args.model or args.effort:
        if not (args.model and args.effort):
            sys.exit("--model and --effort go together")
        choice = {"model": args.model, "effort": args.effort, "grade": None}
    else:
        _, table = load_table(args.repo)
        choice = pick(table, args.grade, args.work, "codex")
    try:
        brief = Path(args.brief).read_text(encoding="utf-8")
    except OSError as exc:
        sys.exit("Cannot read the brief: {}".format(exc))
    if not brief.strip():
        sys.exit("The brief is empty")
    repo = Path(args.repo or ".").resolve()
    out = Path(args.out).resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    if out.exists():
        out.unlink()  # a report left by an earlier run must not pass for this one
    log = out.with_name(out.name + ".log")
    result = {"engine": "codex", "mode": args.mode, "grade": choice.get("grade"), "model": choice["model"],
              "effort": choice["effort"], "task": args.task, "report": str(out), "log": str(log),
              "worktree": None, "branch": None, "commit": None, "changed": [], "timed_out": False,
              "exit_code": None, "ok": False, "error": None}

    def finish(code):
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return code

    cwd = repo
    if args.mode == "write":
        if git(repo, "rev-parse", "--verify", "HEAD").returncode != 0:
            result["error"] = "write mode needs a git repository with at least one commit: " + str(repo)
            return finish(1)
        top = Path(git(repo, "rev-parse", "--show-toplevel").stdout.strip())
        slug = re.sub(r"[^a-z0-9]+", "-", (args.task or "work").lower()).strip("-") or "work"
        name = "codex-{}-{}".format(slug, time.strftime("%H%M%S"))
        worktree, branch = top / ".claude" / "worktrees" / name, "worktree-" + name
        made = git(top, "worktree", "add", "-q", "-b", branch, str(worktree), "HEAD")
        if made.returncode != 0:
            result["error"] = "cannot create the worktree: " + made.stderr.strip()
            return finish(1)
        cwd = worktree / repo.relative_to(top.resolve()) if repo != top.resolve() else worktree
        result.update(worktree=str(worktree), branch=branch)
        if args.prepare:  # e.g. a lockfile install: a fresh worktree has no ignored files, and the sandbox has no network
            prepared = subprocess.run(["bash", "-o", "pipefail", "-c", args.prepare], cwd=cwd, capture_output=True, text=True, check=False)
            if prepared.returncode != 0:
                result["error"] = "prepare command failed ({}): {}".format(prepared.returncode, (prepared.stderr or prepared.stdout)[-400:].strip())
                return finish(1)
    argv = [binary, "exec", "-m", choice["model"], "-c", 'model_reasoning_effort="{}"'.format(choice["effort"]),
            "-s", "workspace-write" if args.mode == "write" else "read-only", "-C", str(cwd),
            "-o", str(out), "--color", "never", "-"]
    with open(log, "wb") as stream:
        try:
            done = subprocess.run(argv, input=brief.encode("utf-8"), stdout=stream, stderr=subprocess.STDOUT,
                                  timeout=args.timeout, check=False)
            result["exit_code"] = done.returncode
        except subprocess.TimeoutExpired:
            result.update(timed_out=True, error="Codex did not finish within {}s".format(args.timeout))
    if args.mode == "write":
        if git(cwd, "status", "--porcelain").stdout.strip():
            git(cwd, "add", "-A")
            message = args.commit_message or "chore: codex {}".format(args.task or "work")
            committed = git(cwd, "commit", "-q", "-m", message)
            if committed.returncode != 0:
                result["error"] = "commit failed; the changes are still in the worktree: " + (committed.stderr or committed.stdout).strip()[-400:]
            else:
                result["commit"] = git(cwd, "rev-parse", "--short", "HEAD").stdout.strip()
                names = git(cwd, "diff", "--name-status", "--no-renames", "HEAD~1", "HEAD").stdout.splitlines()
                result["changed"] = [line.split("\t", 1)[-1] for line in names if line.strip()]
    if not result["timed_out"] and result["exit_code"] == 0 and not out.is_file():
        result["error"] = result["error"] or "Codex finished without writing its report"
    result["ok"] = result["exit_code"] == 0 and not result["timed_out"] and out.is_file() and not result["error"]
    return finish(0 if result["ok"] else 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("table"); p.add_argument("--root")
    p = sub.add_parser("pick"); p.add_argument("--root"); p.add_argument("--engine", choices=ENGINES)
    g = p.add_mutually_exclusive_group(required=True); g.add_argument("--grade"); g.add_argument("--work")
    p = sub.add_parser("check"); p.add_argument("--root")
    p = sub.add_parser("codex"); p.add_argument("--mode", required=True, choices=("read", "write"))
    p.add_argument("--brief", required=True); p.add_argument("--out", required=True); p.add_argument("--repo")
    p.add_argument("--grade"); p.add_argument("--work"); p.add_argument("--model"); p.add_argument("--effort")
    p.add_argument("--task"); p.add_argument("--prepare"); p.add_argument("--commit-message")
    p.add_argument("--timeout", type=int, default=DEFAULT_TIMEOUT)
    args = parser.parse_args()
    if args.cmd == "codex" and not (args.grade or args.work or args.model):
        parser.error("codex needs --grade, --work, or --model with --effort")
    return {"table": cmd_table, "pick": cmd_pick, "check": cmd_check, "codex": cmd_codex}[args.cmd](args)


if __name__ == "__main__":
    sys.exit(main())

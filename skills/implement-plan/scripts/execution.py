#!/usr/bin/env python3
"""Execution record for implement-plan: run checks with recorded evidence, gate task status, detect stale evidence.

Subcommands:
  init   <exec.json> --manifest <plan.tasks.json> [--root DIR] [--exclude PATH ...]
  run    <exec.json> <TASK-ID> --label L [--no-cache]   (runs the plan's tasks[].checks command for L)
  status <exec.json> <TASK-ID> <status> [--note TEXT]
  sync   <exec.json>
  check  <exec.json> [--strict-fresh] [--final] [--scope TASK-ID ...]
  sweep  [--root DIR] [--no-cache]   re-verification of every record

Required checks and their commands come from the plan (version 3 tasks[].checks), not from the executor:
weakening a check means editing the plan, which changes its hash and forces re-validation and sync.
Evidence is recorded by actually running the command; it is never typed in by hand.
A task becomes `verified` only when its latest evidence for every planned check passed and is still current, and all
of its dependencies are verified. Python 3 standard library only.

Keeping verification small:
  - cache: a command that already passed on byte-identical workspace content (in this record or another record of
    the same workspace) is not run again; its result is recorded as reused, with the record that held it and the
    time the command really ran. Failures are never reused, and once the same command has failed on the same
    content a pass is not reused either: the command runs again.
  - scope: a task that declares `touches` in the plan goes stale only when a file under those paths changes.
    A task without `touches`, and a last task (no task with checks depends on it: the full test suite and
    build), goes stale on any workspace change.
  - kind "ui": a task the plan marks as screen/design-only may have no checks and is verified without evidence.
  - records: only the latest evidence per (task, label) is kept; earlier runs survive as `runs`/`failed_runs` counts.
"""

import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

STATUSES = ("pending", "in_progress", "needs_fix", "needs_reverification", "verified", "blocked")
# Tool caches that change on every run; ignored even when untracked in git.
CACHE_DIRS = {"__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", "node_modules", ".next", ".turbo", ".cache"}
SKIP_DIRS = {".git", "node_modules", ".venv", "venv", "__pycache__", "dist", "build", ".next", "target", ".turbo", ".cache"}
EXCLUSION_POLICY = "explicit-files-v4"
# v3 and v4 store the same exact-file exclusions; v4 only adds sibling records at hash time (computed, not stored).
# A v3 record therefore needs no migration: if a sibling record changes its hash, the fingerprint check reports it.
COMPATIBLE_POLICIES = {"explicit-files-v3", EXCLUSION_POLICY}
DEFAULT_TIMEOUT = 1800
REGISTRY = Path(os.environ.get("TMPDIR", "/tmp")) / "claude-clean-architecture" / "executions.list"


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")


def sha256_file(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def load(path):
    return json.loads(Path(path).read_text(encoding="utf-8"))


def run_counts(item):
    """(real runs, failed runs) an evidence item stands for; a reused result is not a run."""
    return (item.get("runs", 0 if item.get("reused_from") else 1),
            item.get("failed_runs", 0 if item["passed"] or item.get("reused_from") else 1))


def compact(path, data):
    """Keep the latest evidence per (task, label) and drop the logs of the rest.

    The latest run is what every verdict uses; older runs only made the record grow. They survive as counters.
    """
    kept = {}
    for item in data.get("evidence", []):
        key = (item["task"], item["label"])
        older = kept.pop(key, None)  # re-insert so the list stays ordered by the latest run
        if older is not None:
            runs, failed = (a + b for a, b in zip(run_counts(older), run_counts(item)))
            item.update(runs=runs, failed_runs=failed)
        kept[key] = item
    if len(kept) == len(data.get("evidence", [])):
        return
    data["evidence_seq"] = next_seq(data) - 1  # ids keep counting up after older items are dropped
    data["evidence"] = list(kept.values())
    logs = logs_dir(path)
    if logs.is_dir():
        used = {Path(item["log"]).name for item in data["evidence"] if item.get("log")}
        for log in logs.glob("*.log"):
            if log.name not in used:
                try:
                    log.unlink()
                except OSError:
                    pass


def next_seq(data):
    return max([data.get("evidence_seq", 0), len(data.get("evidence", []))]
               + [item.get("id", 0) for item in data.get("evidence", [])]) + 1


def logs_dir(exec_path):
    path = Path(exec_path).resolve()
    return path.parent / (path.name.replace(".json", "") + ".logs")


def save(path, data):
    path = Path(path)
    compact(path, data)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    tmp.replace(path)
    try:  # let the Stop guardrail find active execution records
        REGISTRY.parent.mkdir(parents=True, exist_ok=True)
        entries = set(REGISTRY.read_text().splitlines()) if REGISTRY.exists() else set()
        entries.add(str(path.resolve()))
        REGISTRY.write_text("\n".join(sorted(entries)) + "\n")
    except OSError:
        pass


def resolve(exec_path, relative):
    return (Path(exec_path).resolve().parent / relative).resolve()


def read_manifest(path):
    data = load(path)
    tasks = {}
    for task in data.get("tasks", []):
        tasks[task["id"]] = {"depends_on": list(task.get("depends_on", [])), "checks": list(task.get("checks", [])),
                             "touches": task.get("touches"), "kind": task.get("kind"),
                             "definition": definition_hash(task)}
    return tasks


def definition_hash(task):
    """Hash of what the task must deliver and how it is checked. `grade` only says which model does the work,
    so changing it must not invalidate evidence."""
    stable = {key: value for key, value in task.items() if key != "grade"}
    return hashlib.sha256(json.dumps(stable, sort_keys=True, ensure_ascii=False).encode()).hexdigest()


def plan_fields(task):
    """Optional plan fields copied into the record (absent when the plan does not set them)."""
    return {key: task[key] for key in ("touches", "kind") if task.get(key)}


VALIDATOR = Path(__file__).resolve().parents[2] / "plan-implementation" / "scripts" / "validate_plan.py"


def require_valid_plan(manifest):
    """init/sync accept only a plan that passes the installed plan validator (structure, PRD hash, checks)."""
    if not VALIDATOR.is_file():
        sys.exit("Plan validator not found at {}; cannot accept the plan".format(VALIDATOR))
    proc = subprocess.run([sys.executable, str(VALIDATOR), str(manifest)], capture_output=True, text=True, check=False)
    try:
        result = json.loads(proc.stdout)
    except ValueError:
        sys.exit("Plan validator failed: " + (proc.stderr or proc.stdout)[-2000:])
    if not result.get("valid"):
        sys.exit("Plan is invalid; fix and re-validate it first:\n  - " + "\n  - ".join(result.get("errors", [])))


def git(root, *args):
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, check=False)


def snapshot(root, excludes):
    """(mode, [(hashed bytes, path relative to root)]) of the workspace content that verification depends on.

    Excludes plan/execution records. The hashed bytes are exactly what the whole-workspace fingerprint has always
    fed to SHA-256, so existing evidence keeps matching.
    """
    root = Path(root)
    entries = []
    inside = git(root, "rev-parse", "--is-inside-work-tree")
    if inside.returncode == 0 and inside.stdout.strip() == b"true":
        # Hash working-tree content only (tracked + untracked-not-ignored files), never the commit id:
        # committing unchanged files must not make evidence stale (commit-per-task workflow).
        top = Path(git(root, "rev-parse", "--show-toplevel").stdout.decode().strip())
        specs = ["--", str(root)] + [":(exclude)" + str((root / e).resolve()) for e in excludes]
        names = git(top, "ls-files", "--cached", "--others", "--exclude-standard", "-z", *specs).stdout.split(b"\0")
        base = os.path.relpath(root.resolve(), top.resolve())
        # .claude/worktrees/ holds team-mode implementer worktrees: separate checkouts, not this workspace's content.
        for name in sorted(set(n for n in names if n and not CACHE_DIRS.intersection(n.decode().split("/"))
                               and not n.startswith(b".claude/worktrees/"))):
            file = top / name.decode()
            relative = name.decode() if base == "." else os.path.relpath(name.decode(), base)
            if file.is_file():
                entries.append((b"FILE:" + name + b":" + hashlib.sha256(file.read_bytes()).digest(), relative))
            else:
                entries.append((b"MISSING:" + name, relative))
        return "git", entries
    excluded = [(root / e).resolve() for e in excludes]
    for dirpath, dirnames, filenames in os.walk(root):
        current = Path(dirpath).resolve()
        dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS
                             and not any((current / d) == x or x in (current / d).parents for x in excluded))
        for name in sorted(filenames):
            file = current / name
            if any(file == x or x in file.parents for x in excluded):
                continue
            relative = str(file.relative_to(root.resolve()))
            entries.append((relative.encode() + b":" + hashlib.sha256(file.read_bytes()).digest(), relative))
    return "files", entries


def glob_regex(pattern):
    """Regex source for one `touches` glob: `**` crosses folders, `*` and `?` do not, `[..]` and `{a,b}` as usual."""
    out, index = "", 0
    while index < len(pattern):
        char = pattern[index]
        if pattern.startswith("**", index):
            index += 2
            if pattern.startswith("/", index):
                index += 1
                out += "(?:.*/)?"
            else:
                out += ".*"
            continue
        close = pattern.find("]", index + 2) if char == "[" else pattern.find("}", index) if char == "{" else -1
        if char == "*":
            out += "[^/]*"
        elif char == "?":
            out += "[^/]"
        elif char == "[" and close > 0:
            body = pattern[index + 1:close]
            out += "[" + ("^" + body[1:] if body[:1] == "!" else body).replace("\\", "\\\\") + "]"
            index = close
        elif char == "{" and close > 0:
            out += "(?:" + "|".join(glob_regex(part) for part in pattern[index + 1:close].split(",")) + ")"
            index = close
        else:
            out += re.escape(char)
        index += 1
    return out


def touch_matcher(patterns):
    """Whether a workspace-relative path is in a task's `touches`: under a listed path, or matched by a listed glob.

    Same reading as the plan validator: `./` and repeated `/` are ignored, letter case is folded, `.` is everything.
    A glob also covers everything below a folder it matches, so the scope errs on the wide side.
    """
    sources = []
    for pattern in patterns:
        clean = "/".join(part for part in pattern.split("/") if part not in ("", ".")).casefold()
        sources.append(glob_regex(clean) if clean else ".*")
    compiled = re.compile("(?:" + "|".join(sources) + ")(?:/.*)?$") if sources else None
    return lambda path: bool(compiled and compiled.match(path.replace(os.sep, "/").casefold()))


def digest(snap, touches=None):
    """Fingerprint of a snapshot: all of it, or only the files in `touches`."""
    mode, entries = snap
    matches = touch_matcher(touches) if touches else None
    sha = hashlib.sha256()
    for token, relative in entries:
        if matches is None or matches(relative):
            sha.update(token)
    return mode + ":" + sha.hexdigest()


def fingerprint(root, excludes):
    """Hash of the workspace content that verification depends on (excluding plan/execution records)."""
    return digest(snapshot(root, excludes))


class Freshness:
    """The workspace as it is now: its whole fingerprint, and the fingerprint of any task's `touches` scope."""

    def __init__(self, exec_path, data):
        root = resolve(exec_path, data["workspace"]["root"])
        self.snap = snapshot(root, data["workspace"]["exclude"] + sibling_record_excludes(root, exec_path))
        self.full = digest(self.snap)
        self.scopes = {}

    def scope(self, touches):
        key = tuple(touches)
        if key not in self.scopes:
            self.scopes[key] = digest(self.snap, touches)
        return self.scopes[key]

    def stale(self, record, item, whole=False):
        """Evidence of a task with `touches` is stale when those files changed; otherwise when anything changed.

        `whole` judges against the whole workspace even with `touches`: for the plan's last tasks, which hold the
        full test suite and build. Tests also read files outside the paths a task edits (shared modules, config,
        lockfiles), so only the whole workspace shows that the final safety net ran on the final code.
        """
        if not whole and record.get("touches") and item.get("scope_fingerprint"):
            return item["scope_fingerprint"] != self.scope(record["touches"])
        return item["fingerprint"] != self.full


def _looks_like(path, keys):
    try:
        data = load(path)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) and all(k in data for k in keys) else None


def sibling_records(root, own):
    """[(path, record)] of the OTHER execution records in the same workspace (by content, never by name alone)."""
    root, own = Path(root).resolve(), Path(own).resolve()
    inside = git(root, "rev-parse", "--is-inside-work-tree")
    if inside.returncode == 0 and inside.stdout.strip() == b"true":
        listed = git(root, "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", "*.execution.json").stdout.split(b"\0")
        candidates = [root / n.decode() for n in listed if n]
    else:
        candidates = []
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
            candidates += [Path(dirpath) / f for f in filenames if f.endswith(".execution.json")]
    found = []
    for path in sorted(p.resolve() for p in candidates):
        if path == own or not path.is_file():
            continue
        record = _looks_like(path, ("workspace", "tasks", "plan"))
        if record is not None:
            found.append((path, record))
    return found


def sibling_record_excludes(root, own):
    """Files owned by OTHER execution records in the same workspace (record, temp file, logs, summaries, their plan JSON).

    Without this, recording evidence in one feature's record changes the workspace hash of every other record,
    so two workflows in one repository keep marking each other's evidence stale. Only files that actually are
    execution records (and the task manifests they point to) are excluded; product files are never matched by name.
    """
    root = Path(root).resolve()
    result = []
    for path, record in sibling_records(root, own):
        manifest = path
        try:
            candidate = resolve(path, record["plan"]["manifest"])
            if _looks_like(candidate, ("version", "tasks", "prd")) is not None:
                manifest = candidate
        except (KeyError, TypeError):
            pass
        result += record_excludes(path, manifest, root)
    return sorted(set(result))


def record_excludes(exec_path, manifest, root):
    """Exact paths the tool owns, plus the sibling human summaries (<slug>.execution.md, .review.md, .workflow.md)."""
    path = Path(exec_path).resolve()
    stem = path.name[:-len(".execution.json")] if path.name.endswith(".execution.json") else path.stem
    logs = path.parent / (path.name.replace(".json", "") + ".logs")
    summaries = [path.parent / "{}.{}.md".format(stem, kind) for kind in ("execution", "review", "workflow")]
    return [os.path.relpath(p, root) for p in [path, path.with_suffix(path.suffix + ".tmp"), logs, Path(manifest).resolve()] + summaries]


def checked_user_excludes(raw, root):
    """User exclusions must be exact files: a directory could hide product source or tests."""
    result = []
    for entry in raw:
        target = (root / entry).resolve()
        if entry.endswith("/") or target.is_dir() or target == root or target in root.parents:
            sys.exit("--exclude accepts exact files only, not directories: " + entry)
        result.append(os.path.relpath(target, root))
    return result


def required(record):
    return [c["label"] for c in record.get("checks", [])]


def find_check(record, label):
    return next((c for c in record.get("checks", []) if c["label"] == label), None)


def policy_hash(task):
    return hashlib.sha256(json.dumps(task.get("checks", []), sort_keys=True).encode()).hexdigest()


def plan_errors(exec_path, data):
    try:
        manifest = resolve(exec_path, data["plan"]["manifest"])
        if sha256_file(manifest) != data["plan"]["sha256"]:
            return ["Plan manifest changed; re-validate the plan and run sync before verification"]
    except (OSError, ValueError, KeyError) as exc:
        return ["Cannot read plan manifest: " + str(exc)]
    return []


def latest_by_label(data, task):
    latest = {}
    for item in data["evidence"]:
        if item["task"] == task:
            latest[item["label"]] = item
    return latest


def reusable(exec_path, data, root, task, label, command, cwd, require_output, workspace):
    """A passing run of the same command on byte-identical workspace content, here or in a sibling record.

    Returns (record path, evidence item), or None when there is none or the command also failed on that content.
    Prefers this task's own evidence for the label (the reuse replaces it, so its log can be kept), then a real
    run, then another reused result.
    """
    own = Path(exec_path).resolve()
    sources = [(own, data)]
    for path, record in sibling_records(root, own):
        try:
            same_root = resolve(path, record["workspace"]["root"]) == root
        except (KeyError, TypeError):
            same_root = False
        if same_root and isinstance(record.get("evidence"), list):
            sources.append((path, record))
    matches = []
    for path, record in sources:
        for item in reversed(record["evidence"]):
            if not (item.get("command") == command and item.get("fingerprint") == workspace
                    and (item.get("require_output") or "") == (require_output or "")
                    and (root / item.get("cwd", ".")).resolve() == cwd):
                continue
            # The same command failed on the same content: its result depends on something the hash does not
            # cover (ignored files, environment, services, flakiness), so a pass is no evidence. Run it again.
            if not item.get("passed"):
                return None
            matches.append((path, item))
    mine = [m for m in matches if m[0] == own and (m[1].get("task"), m[1].get("label")) == (task, label)]
    real = [m for m in matches if not m[1].get("reused_from")]
    return (mine or real or matches or [None])[0]


def is_last(data, task):
    """No task that has checks depends on `task`: the end of the plan, where the full test suite and build run.

    A dependent without checks (a screen/design-only task) verifies nothing, so it does not move the end of the
    plan past the task that holds the full suite.
    """
    return not any(task in rec["depends_on"] and required(rec) for rec in data["tasks"].values())


def task_problems(data, task, fresh):
    """Why `task` may not be verified right now (empty list = ok). `fresh` is a Freshness, or None to skip staleness."""
    problems = []
    record = data["tasks"][task]
    labels = required(record)
    if not labels and record.get("kind") != "ui":
        problems.append(task + " has no executable checks in the plan; add tasks[].checks (plan version 3), re-validate, then sync")
    if data["workspace"].get("exclusion_policy") not in COMPATIBLE_POLICIES:
        problems.append("Legacy folder exclusions may hide source changes; run sync and rerun checks")
    last = is_last(data, task)
    scoped = bool(record.get("touches")) and not last
    latest = latest_by_label(data, task)
    if labels and not latest:
        problems.append(task + " has no recorded evidence")
    for label in labels:
        if label not in latest:
            problems.append("{} missing required check '{}'".format(task, label))
    for label, item in sorted((label, item) for label, item in latest.items() if label in labels):
        if item.get("command") != find_check(record, label)["command"]:
            problems.append("{} '{}' evidence ran a different command than the plan".format(task, label))
        if item.get("task_definition") != record["definition"]:
            problems.append("{} '{}' evidence is stale: task definition changed or was not recorded".format(task, label))
        if item.get("check_policy") != policy_hash(record):
            problems.append("{} '{}' evidence is stale: required checks changed or were not recorded".format(task, label))
        if not item["passed"]:
            problems.append("{} latest '{}' run failed ({})".format(task, label, item["result"]))
        elif fresh is not None and fresh.stale(record, item, whole=last):
            what = "files in its touches" if scoped and item.get("scope_fingerprint") else "workspace"
            problems.append("{} '{}' evidence is stale: {} changed after {}".format(task, label, what, item["finished_at"]))
    for dep in data["tasks"][task]["depends_on"]:
        if data["tasks"].get(dep, {}).get("status") != "verified":
            problems.append("{} depends on {} which is not verified".format(task, dep))
    return problems


def cmd_init(args):
    exec_path = Path(args.execution)
    if exec_path.exists():
        sys.exit("Execution record already exists: {} (use sync)".format(exec_path))
    manifest = Path(args.manifest).resolve()
    require_valid_plan(manifest)
    tasks = read_manifest(manifest)
    base = exec_path.resolve().parent
    root = Path(args.root).resolve() if args.root else Path.cwd().resolve()
    for entry in args.exclude:
        if entry.endswith("/") or entry.endswith(os.sep) or Path(entry).is_dir():
            sys.exit("--exclude accepts exact files only, not directories: " + entry)
    user_excludes = checked_user_excludes([os.path.relpath(Path(e).resolve(), root) for e in args.exclude], root)
    excludes = record_excludes(exec_path, manifest, root) + user_excludes
    data = {
        "version": 1,
        "plan": {"manifest": os.path.relpath(manifest, base), "sha256": sha256_file(manifest)},
        "workspace": {"root": os.path.relpath(root, base), "exclude": excludes,
                      "user_exclude": user_excludes, "exclusion_policy": EXCLUSION_POLICY},
        "tasks": {tid: {"status": "pending", "depends_on": t["depends_on"], "definition": t["definition"],
                        "checks": t["checks"], **plan_fields(t), "note": "", "updated_at": now()} for tid, t in tasks.items()},
        "retired_tasks": {},
        "evidence": [],
    }
    exec_path.parent.mkdir(parents=True, exist_ok=True)
    save(exec_path, data)
    print("Initialized {} with {} tasks (all pending).".format(exec_path, len(tasks)))
    missing = [tid for tid, t in tasks.items() if not t["checks"] and t["kind"] != "ui"]
    if missing:
        print("Warning: no tasks[].checks in the plan for " + ", ".join(missing) + "; they cannot be verified until the plan is migrated to version 3")


def cmd_run(args):
    data = load(args.execution)
    if args.task not in data["tasks"]:
        sys.exit("Unknown task: " + args.task)
    problems = plan_errors(args.execution, data)
    if problems:
        sys.exit("; ".join(problems))
    record = data["tasks"][args.task]
    if args.command:
        sys.exit("run takes no command: it runs the plan's tasks[].checks command for --label")
    labels = required(record)
    if not labels and record.get("kind") == "ui":
        sys.exit(args.task + " is a kind \"ui\" task with no planned checks: nothing to run; mark it verified when the change is done")
    if not labels:
        sys.exit(args.task + " has no executable checks in the plan; add tasks[].checks (plan version 3), re-validate, then sync")
    label = args.label or (labels[0] if len(labels) == 1 else None)
    check_def = find_check(record, label) if label else None
    if not check_def:
        sys.exit("Unknown check label: {} (planned checks for {}: {})".format(label, args.task, ", ".join(labels)))
    command = check_def["command"]
    timeout = check_def.get("timeout", DEFAULT_TIMEOUT)
    require_output = check_def.get("require_output")
    root = resolve(args.execution, data["workspace"]["root"])
    cwd = (root / check_def.get("cwd", ".")).resolve()
    seq = next_seq(data)
    started = now()
    state = Freshness(args.execution, data)
    before = state.full

    def record_evidence(passed, result, code, timed_out, state, log=None, reused=None):
        item = {"id": seq, "task": args.task, "label": label, "command": command, "cwd": os.path.relpath(cwd, root),
                "started_at": started, "finished_at": now(), "exit_code": code, "timed_out": timed_out,
                "require_output": require_output, "passed": passed, "result": result, "log": log,
                "fingerprint": state.full, "task_definition": record["definition"], "check_policy": policy_hash(record)}
        if reused:
            # A reuse says which record held the result and when the command really ran. It does not point at an
            # evidence id: records keep only the latest evidence per check, so an id can be gone by the next run.
            item.update(reused_from=reused["record"], ran_at=reused["ran_at"])
        if record.get("touches"):
            item["scope_fingerprint"] = state.scope(record["touches"])
        data["evidence"].append(item)
        data["evidence_seq"] = seq
        if not passed and record["status"] == "verified":
            record.update(status="needs_fix", note="auto: '{}' failed after verification".format(label), updated_at=now())
        save(args.execution, data)
        return item

    # The same command on byte-identical workspace content gives the same result, so it is not run twice.
    # A sweep also remembers failures for its own duration; across runs only a pass is reused.
    cache = getattr(args, "cache", None)
    key = (command, str(cwd), require_output or "", before)
    hit = cache.get(key) if cache is not None else None
    if hit is None and not getattr(args, "no_cache", False):
        source = reusable(args.execution, data, root, args.task, label, command, cwd, require_output, before)
        if source:
            path, found = source
            replaced = path == Path(args.execution).resolve() and (found.get("task"), found.get("label")) == (args.task, label)
            hit = {"passed": True, "result": "exit 0", "exit_code": 0, "timed_out": False, "record": path.name,
                   "ran_at": found.get("ran_at") or found.get("finished_at"),
                   "log": found.get("log") if replaced else None}  # the replaced evidence hands its log over
    if hit is not None:
        note = "reused: {}, ran {}".format(hit["record"], hit["ran_at"])
        record_evidence(hit["passed"], "{} ({})".format(hit["result"], note), hit["exit_code"], hit["timed_out"],
                        state, log=hit.get("log"), reused=hit)
        print("--- evidence #{} {} [{}]: {} ({})".format(seq, args.task, label, "PASS" if hit["passed"] else "FAIL", note))
        return 0 if hit["passed"] else 1
    logs = logs_dir(args.execution)
    logs.mkdir(parents=True, exist_ok=True)
    log = logs / "{:04d}-{}.log".format(seq, args.task)
    argv = ["bash", "-o", "pipefail", "-c", command]
    timed_out = False
    with open(log, "wb") as out:
        try:
            proc = subprocess.run(argv, cwd=cwd, stdout=out, stderr=subprocess.STDOUT, timeout=timeout, check=False)
            code = proc.returncode
        except subprocess.TimeoutExpired:
            code, timed_out = None, True
        except OSError as exc:
            out.write(("Cannot run command: " + str(exc)).encode())
            code = 127
    text = log.read_text(encoding="utf-8", errors="replace")
    missing_output = bool(require_output) and not re.search(require_output, text, re.M)
    after = Freshness(args.execution, data)
    changed = before != after.full
    passed = code == 0 and not timed_out and not missing_output and not changed
    result = "timeout after {}s".format(timeout) if timed_out else "exit {}".format(code)
    if missing_output:
        result += ", required output not found: " + require_output
    if changed:
        result += ", workspace changed during check; rerun on stable code"
    item = record_evidence(passed, result, code, timed_out, after, log=os.path.relpath(log, Path(args.execution).resolve().parent))
    if cache is not None and not changed:
        cache[key] = {"passed": passed, "result": result, "exit_code": code, "timed_out": timed_out,
                      "record": Path(args.execution).name, "ran_at": item["finished_at"]}
    if not getattr(args, "quiet", False):
        tail = "\n".join(text.splitlines()[-40:])
        print(tail)
    print("--- evidence #{} {} [{}]: {}".format(seq, args.task, label, "PASS" if passed else "FAIL (" + result + ")"))
    return 0 if passed else 1


def cmd_status(args):
    data = load(args.execution)
    if args.task not in data["tasks"]:
        sys.exit("Unknown task: " + args.task)
    if args.status == "blocked" and not args.note:
        sys.exit("blocked needs --note with the blocker and the action required")
    if args.status == "verified":
        fresh = Freshness(args.execution, data)
        problems = plan_errors(args.execution, data) + task_problems(data, args.task, fresh)
        pending = list(data["tasks"][args.task]["depends_on"])
        visited = {args.task}
        while pending:
            dep = pending.pop()
            if dep in visited:
                continue
            visited.add(dep)
            if dep in data["tasks"]:
                problems.extend(task_problems(data, dep, fresh))
                pending.extend(data["tasks"][dep]["depends_on"])
        if problems:
            print("Refusing to mark {} verified:".format(args.task))
            for p in problems:
                print("  - " + p)
            return 1
    data["tasks"][args.task].update(status=args.status, note=args.note or "", updated_at=now())
    save(args.execution, data)
    print("{} -> {}".format(args.task, args.status))
    return 0


def cmd_require(args):
    sys.exit("require was removed: required checks and commands come from the plan's tasks[].checks (version 3). "
             "Edit the plan, re-validate it, then run sync.")


def cmd_sync(args):
    data = load(args.execution)
    manifest = resolve(args.execution, data["plan"]["manifest"])
    require_valid_plan(manifest)
    tasks = read_manifest(manifest)
    changes = []
    workspace = data["workspace"]
    root = resolve(args.execution, workspace["root"])
    if workspace.get("exclusion_policy") in COMPATIBLE_POLICIES and workspace.get("exclusion_policy") != EXCLUSION_POLICY:
        workspace["exclusion_policy"] = EXCLUSION_POLICY
        changes.append("exclusion policy label updated to " + EXCLUSION_POLICY + " (compatible; evidence kept)")
    if workspace.get("exclusion_policy") != EXCLUSION_POLICY:
        legacy = workspace.get("user_exclude", workspace["exclude"][1:])
        workspace.update(exclude=record_excludes(args.execution, manifest, root) + checked_user_excludes(legacy, root),
                         user_exclude=checked_user_excludes(legacy, root), exclusion_policy=EXCLUSION_POLICY)
        for task in data["tasks"].values():
            if task["status"] == "verified":
                task.update(status="needs_reverification", note="workspace exclusions migrated to " + EXCLUSION_POLICY)
        changes.append("migrated exclusions to " + EXCLUSION_POLICY + "; rerun planned checks")
    for tid, t in tasks.items():
        if tid not in data["tasks"]:
            data["tasks"][tid] = {"status": "pending", "depends_on": t["depends_on"], "definition": t["definition"],
                                  "checks": t["checks"], **plan_fields(t), "note": "added by sync", "updated_at": now()}
            changes.append("added " + tid)
            continue
        rec = data["tasks"][tid]
        rec.pop("required_labels", None)
        for field in ("touches", "kind"):
            rec.pop(field, None)
        rec.update(plan_fields(t))
        if rec.get("checks") != t["checks"]:
            rec.setdefault("check_history", []).append({"at": now(), "before": [c["label"] + ": " + c["command"] for c in rec.get("checks", [])],
                                                        "after": [c["label"] + ": " + c["command"] for c in t["checks"]]})
            rec["checks"] = t["checks"]
        if rec["definition"] != t["definition"]:
            rec.update(depends_on=t["depends_on"], definition=t["definition"], updated_at=now())
            if rec["status"] == "verified":
                rec.update(status="needs_reverification", note="sync: task definition changed in plan")
            changes.append("changed " + tid)
    for tid in [t for t in data["tasks"] if t not in tasks]:
        data["retired_tasks"][tid] = data["tasks"].pop(tid)
        changes.append("retired " + tid)
    data["plan"]["sha256"] = sha256_file(manifest)
    save(args.execution, data)
    print("Synced with plan: " + (", ".join(changes) if changes else "no task changes"))


def check(exec_path, strict_fresh=False, final=False, scope=None):
    errors, warnings = [], []
    try:
        data = load(exec_path)
    except (OSError, ValueError) as exc:
        return {"valid": False, "errors": ["Cannot read execution record: " + str(exc)], "warnings": []}
    manifest = resolve(exec_path, data["plan"]["manifest"])
    try:
        planned = read_manifest(manifest)
        if sha256_file(manifest) != data["plan"]["sha256"]:
            errors.append("Plan manifest changed since this record was synced; re-validate the plan, then run sync")
    except (OSError, ValueError, KeyError) as exc:
        errors.append("Cannot read plan manifest: " + str(exc))
        planned = {}
    for tid in planned:
        if tid not in data["tasks"]:
            errors.append("Planned task missing from execution record: " + tid)
    for tid, rec in data["tasks"].items():
        if rec["status"] not in STATUSES:
            errors.append("{} has invalid status {}".format(tid, rec["status"]))
        if planned and tid not in planned:
            errors.append("Execution task not in plan: " + tid)
        if rec["status"] == "blocked" and not rec.get("note"):
            errors.append(tid + " is blocked without a note")
    fresh = Freshness(exec_path, data)
    stale_tasks = []
    for tid, rec in data["tasks"].items():
        if rec["status"] != "verified":
            continue
        problems = task_problems(data, tid, fresh)
        hard = [p for p in problems if "is stale" not in p]
        stale = [p for p in problems if "is stale" in p]
        errors.extend(hard)
        if stale:
            stale_tasks.append(tid)
            (errors if strict_fresh or final else warnings).extend(
                p + " (rerun its checks or mark it needs_reverification)" for p in stale)
    if final:
        targets = scope or list(data["tasks"])
        for tid in targets:
            if tid not in data["tasks"]:
                errors.append("Scope task not in execution record: " + tid)
            elif data["tasks"][tid]["status"] != "verified":
                errors.append("{} is {}, not verified".format(tid, data["tasks"][tid]["status"]))
    verified_now = set()
    while True:
        ready = {tid for tid, rec in data["tasks"].items()
                 if rec["status"] == "verified" and not task_problems(data, tid, fresh)
                 and all(dep in verified_now for dep in rec["depends_on"])}
        if ready <= verified_now:
            break
        verified_now.update(ready)
    available = [tid for tid, rec in data["tasks"].items()
                 if rec["status"] in ("pending", "in_progress", "needs_fix", "needs_reverification")
                 and all(dep in verified_now for dep in rec["depends_on"])]
    if errors:
        available = []
    counts = {s: sum(1 for r in data["tasks"].values() if r["status"] == s) for s in STATUSES}
    return {"valid": not errors, "errors": errors, "warnings": warnings, "status_counts": counts,
            "stale_verified_tasks": stale_tasks, "next_available_tasks": available,
            "excluded_paths": data["workspace"]["exclude"],
            "sibling_record_paths": sibling_record_excludes(resolve(exec_path, data["workspace"]["root"]), exec_path)}


def cmd_check(args):
    result = check(args.execution, args.strict_fresh, args.final, args.scope)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result["valid"] else 1


def find_records(root):
    """Execution records under root (content-checked, never node_modules or other skipped folders)."""
    found = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS and not d.endswith(".logs"))
        for name in sorted(filenames):
            path = Path(dirpath) / name
            if name.endswith(".execution.json") and _looks_like(path, ("tasks", "evidence", "workspace")):
                found.append(path)
    return found


def task_order(data):
    order, seen = [], set()
    def visit(task):
        if task in seen or task not in data["tasks"]:
            return
        seen.add(task)
        for dep in data["tasks"][task]["depends_on"]:
            visit(dep)
        order.append(task)
    for task in data["tasks"]:
        visit(task)
    return order


def cmd_sweep(args):
    """Re-verification of every record under root: every planned check of every verified task, in dependency order.
    A command that already passed on byte-identical workspace content is reused, not run again (--no-cache runs all)."""
    root = Path(args.root or ".").resolve()
    records = find_records(root)
    if not records:
        print("No execution records under " + str(root))
        return 0
    cache, failed, skipped = {}, [], []
    for rec in records:
        data = load(rec)
        problems = plan_errors(rec, data)
        if problems:
            failed.append("{}: plan problems: {}".format(rec.name, "; ".join(problems)))
            continue
        for task in task_order(data):
            status = data["tasks"][task]["status"]
            if status not in ("verified", "needs_reverification"):
                skipped.append("{} {} ({})".format(rec.name, task, status))
                continue
            ok = True
            for label in required(data["tasks"][task]):
                ns = argparse.Namespace(execution=str(rec), task=task, label=label, command=[], cache=cache, quiet=True,
                                        no_cache=args.no_cache)
                ok = (cmd_run(ns) == 0) and ok
            if ok:
                ns = argparse.Namespace(execution=str(rec), task=task, status="verified", note=None)
                ok = cmd_status(ns) == 0
            if not ok:
                failed.append("{} {}".format(rec.name, task))
            data = load(rec)
    finals = []
    for rec in records:
        result = check(str(rec), final=True)
        if not result["valid"]:
            finals.append(rec.name)
    print("== sweep: {} records, {} distinct commands run".format(len(records), len(cache)))
    for line in skipped:
        print("skipped (not verified): " + line)
    for line in failed:
        print("FAILED: " + line)
    for name in finals:
        print("not final: " + name)
    return 1 if failed or finals else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("init"); p.add_argument("execution"); p.add_argument("--manifest", required=True)
    p.add_argument("--root"); p.add_argument("--exclude", action="append", default=[])
    p = sub.add_parser("run"); p.add_argument("execution"); p.add_argument("task"); p.add_argument("--label")
    p.add_argument("--no-cache", action="store_true", help="run the command even if it already passed on identical content")
    p = sub.add_parser("status"); p.add_argument("execution"); p.add_argument("task")
    p.add_argument("status", choices=STATUSES); p.add_argument("--note")
    p = sub.add_parser("require"); p.add_argument("execution"); p.add_argument("task")
    p.add_argument("--labels", nargs="*"); p.add_argument("--note")
    p = sub.add_parser("sync"); p.add_argument("execution")
    p = sub.add_parser("check"); p.add_argument("execution"); p.add_argument("--strict-fresh", action="store_true")
    p.add_argument("--final", action="store_true"); p.add_argument("--scope", nargs="*")
    p = sub.add_parser("sweep"); p.add_argument("--root")
    p.add_argument("--no-cache", action="store_true", help="run every command once even if it already passed on identical content")
    argv = sys.argv[1:]
    command = []
    if "--" in argv:  # everything after the first -- is the command, never parsed as options
        split = argv.index("--")
        argv, command = argv[:split], argv[split + 1:]
    args = parser.parse_args(argv)
    args.command = command
    handler = {"init": cmd_init, "run": cmd_run, "require": cmd_require, "status": cmd_status, "sync": cmd_sync, "check": cmd_check, "sweep": cmd_sweep}[args.cmd]
    return handler(args) or 0


if __name__ == "__main__":
    sys.exit(main())

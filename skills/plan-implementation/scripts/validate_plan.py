#!/usr/bin/env python3
"""Read-only checks for a PRD-linked task graph; not a semantic PRD review."""

import argparse
from collections import deque
import hashlib
import json
from pathlib import Path
import re
import sys


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("Duplicate JSON key: " + key)
        result[key] = value
    return result


def reject_constant(value):
    raise ValueError("Nonstandard JSON constant: " + value)


PLACEHOLDER = re.compile(r"REPLACE_WITH|Replace with|\bTODO\b|\bTBD\b|\bTBA\b|\bFIXME\b|\bXXX\b|\?\?\?|미정\s*$|추후\s*작성", re.I)
MEANINGLESS = re.compile(r"^(done|ok|n/?a|none|yes|no|pass|test|tests|완료|확인|테스트|검증|없음|-+|\.+)$", re.I)
MIN_LENGTH = {"title": 3, "completion_criteria": 6, "verification": 6, "question": 6}
# Version 3 executable checks: commands that cannot fail, or that hide failure, are not checks.
CHECK_LABEL = re.compile(r"[a-z0-9][a-z0-9._-]*")
TRIVIAL_COMMAND = re.compile(r"^\s*(true|false|:|exit(\s+\d+)?|echo\b.*|printf\b.*|sleep\b.*|cat\b.*|ls\b.*|pwd)\s*$")
MASKING_COMMAND = re.compile(r"\|\|\s*(true|:|exit\s+0|echo\b)|;\s*(true|:|exit\s+0)\s*$|\bset\s+\+e\b|--passWithNoTests|--pass-with-no-tests|--exit-zero|--no-fail")
# How much a task must be verified: "ui" (screen/design only) may have no checks; the others need at least one.
KINDS = ("ui", "state", "architecture")
# Which grade of model the coordinator gives the task (its grade table maps A-D to an agent, model and effort).
GRADES = ("A", "B", "C", "D")
# A require_output that pins an exact count ("228 passed") breaks as soon as a later task adds a test.
PINNED_COUNT = re.compile(r"(?<![\[\\{\d])\d{2,}\s*(passed|tests?|total|specs?|examples?)\b")


def section_text(markdown, task_id):
    """Text of the Markdown section whose heading names task_id, up to the next TASK or ## heading."""
    lines = markdown.splitlines()
    start = None
    for index, line in enumerate(lines):
        if re.match(r"^#{2,6}\s+" + re.escape(task_id) + r"\b", line):
            start = index
            break
    if start is None:
        return None
    end = len(lines)
    for index in range(start + 1, len(lines)):
        if re.match(r"^#{2,6}\s+TASK-", lines[index]) or re.match(r"^##\s", lines[index]):
            end = index
            break
    return "\n".join(lines[start:end])


GLOB_CHARS = re.compile(r"[*?\[{]")


def touches_overlap(left, right):
    """Conservative: two `touches` lists overlap when any path/glob of one can cover a path of the other.

    Paths are compared after dropping `./` and repeated `/` and folding letter case (case-insensitive file
    systems treat `src/X` and `src/x` as one file). `.` or a glob with no literal prefix covers the whole workspace.
    """
    def split(pattern):
        cut = GLOB_CHARS.search(pattern)
        head = pattern[:cut.start()] if cut else pattern
        parts = [part for part in head.split("/") if part not in ("", ".")]
        prefix = "/".join(parts).casefold()
        if cut and parts and head.endswith("/"):
            prefix += "/"  # `src/**` must not cover `srcfoo/x`
        return prefix, bool(cut)

    def covers(prefix, is_glob, other):
        if is_glob or not prefix:  # a glob covers by string prefix; "" is the workspace root
            return other.startswith(prefix)
        return other == prefix or other.startswith(prefix + "/")

    for a in left:
        for b in right:
            (pa, ga), (pb, gb) = split(a), split(b)
            if covers(pa, ga, pb) or covers(pb, gb, pa):
                return True
    return False


def validate(manifest_path, plan_path=None):
    errors = []
    warnings = []
    result = {
        "valid": False, "errors": errors, "warnings": warnings, "topological_order": [],
        "blocked_tasks": [], "currently_available_tasks": [], "parallel_groups": [],
    }

    def meaningful(value, kind, label):
        if not value:
            return
        if PLACEHOLDER.search(value):
            errors.append(label + " is a placeholder: " + value)
        elif MEANINGLESS.match(value) or len(value) < MIN_LENGTH[kind]:
            errors.append(label + " is too vague to verify: " + value)

    def object_fields(value, fields, label, optional=frozenset()):
        if not isinstance(value, dict):
            errors.append(label + " must be an object")
            return False
        missing, extra = fields - value.keys(), value.keys() - fields - optional
        if missing:
            errors.append(label + " missing fields: " + ", ".join(sorted(missing)))
        if extra:
            errors.append(label + " unknown fields: " + ", ".join(sorted(extra)))
        return not missing and not extra

    def text(value, label):
        if not isinstance(value, str) or not value.strip():
            errors.append(label + " must be a non-empty string")
            return ""
        if value != value.strip():
            errors.append(label + " must not have leading/trailing whitespace")
        return value

    def text_list(value, label, nonempty=False):
        if not isinstance(value, list):
            errors.append(label + " must be an array")
            return []
        if nonempty and not value:
            errors.append(label + " must not be empty")
        items = [text(item, label + " item") for item in value]
        if len(set(items)) != len(items):
            errors.append(label + " contains duplicate entries")
        return items

    path = Path(manifest_path)
    try:
        data = json.loads(path.read_text(encoding="utf-8"),
                          object_pairs_hook=unique_object, parse_constant=reject_constant)
    except (OSError, ValueError, UnicodeError, RecursionError) as exc:
        errors.append("Cannot read task manifest: " + str(exc))
        return result

    if not object_fields(data, {"version", "prd", "requirements", "tasks", "blockers"}, "manifest"):
        return result
    version = data["version"]
    if type(version) is not int or version not in (1, 2, 3):
        errors.append("version must be integer 1, 2 or 3")
        return result
    prd = data["prd"]
    prd_bytes = None
    prd_fields = {"path", "sha256"} | ({"id_prefixes", "out_of_scope"} if version >= 2 else set())
    if object_fields(prd, prd_fields, "prd"):
        prd_path = text(prd["path"], "prd.path")
        digest = text(prd["sha256"], "prd.sha256")
        if not re.fullmatch(r"[0-9a-f]{64}", digest):
            errors.append("prd.sha256 must be the actual lowercase SHA-256")
        elif prd_path:
            try:
                prd_bytes = (path.parent / prd_path).read_bytes()
                if hashlib.sha256(prd_bytes).hexdigest() != digest:
                    errors.append("PRD hash mismatch: review the changed PRD before updating the plan")
            except (OSError, ValueError) as exc:
                errors.append("Cannot read PRD: " + str(exc))
        if version >= 2:
            prefixes = text_list(prd["id_prefixes"], "prd.id_prefixes")
            for prefix in prefixes:
                if prefix and not re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", prefix):
                    errors.append("prd.id_prefixes item must be letters/digits like REQ or AC: " + prefix)
            out_of_scope = text_list(prd["out_of_scope"], "prd.out_of_scope")
    if version == 1:
        warnings.append("version 1 manifest: PRD IDs were not cross-checked; migrate to version 3")
    if version < 3:
        warnings.append("version {} manifest has no executable tasks[].checks; implement-plan cannot verify its tasks until it is migrated to version 3".format(version))

    for key in ("requirements", "tasks", "blockers"):
        if not isinstance(data[key], list):
            errors.append(key + " must be an array")
    if errors:
        return result
    if not data["requirements"]:
        errors.append("No in-scope requirements")
    if not data["tasks"]:
        errors.append("No tasks")

    requirements = {}
    for index, req in enumerate(data["requirements"]):
        label = "requirements[{}]".format(index)
        if not object_fields(req, {"id", "acceptance_criteria"}, label):
            continue
        identifier = text(req["id"], label + ".id")
        criteria = text_list(req["acceptance_criteria"], label + ".acceptance_criteria", True)
        if identifier in requirements:
            errors.append("Duplicate requirement ID: " + identifier)
        requirements[identifier] = set(criteria)

    tasks = {}
    task_fields = {"id", "title", "requirements", "acceptance_criteria", "depends_on",
                   "completion_criteria", "verification"} | ({"checks"} if version >= 3 else set())

    def checks(value, label, may_be_empty=False):
        if not isinstance(value, list) or not (value or may_be_empty):
            errors.append(label + " must be a non-empty array of {label, command} objects (only a kind \"ui\" task may have none)")
            return
        seen = set()
        for index, check in enumerate(value):
            item = "{}[{}]".format(label, index)
            if not isinstance(check, dict):
                errors.append(item + " must be an object")
                continue
            missing = {"label", "command"} - check.keys()
            extra = check.keys() - {"label", "command", "cwd", "timeout", "require_output"}
            if missing or extra:
                errors.append(item + (" missing fields: " + ", ".join(sorted(missing)) if missing else "")
                              + (" unknown fields: " + ", ".join(sorted(extra)) if extra else ""))
                continue
            name = text(check["label"], item + ".label")
            if name and not CHECK_LABEL.fullmatch(name):
                errors.append(item + ".label must be lowercase letters, digits, '.', '_' or '-': " + name)
            if name in seen:
                errors.append(label + " has duplicate label: " + name)
            seen.add(name)
            command = text(check["command"], item + ".command")
            if command and PLACEHOLDER.search(command):
                errors.append(item + ".command is a placeholder: " + command)
            elif command and TRIVIAL_COMMAND.match(command):
                errors.append(item + ".command cannot fail or does not test anything: " + command)
            elif command and MASKING_COMMAND.search(command):
                errors.append(item + ".command hides failures: " + command)
            if "cwd" in check:
                cwd = text(check["cwd"], item + ".cwd")
                if cwd and (cwd.startswith("/") or ".." in Path(cwd).parts):
                    errors.append(item + ".cwd must be relative to the workspace root without '..': " + cwd)
            if "timeout" in check and (type(check["timeout"]) is not int or not 1 <= check["timeout"] <= 86400):
                errors.append(item + ".timeout must be an integer between 1 and 86400 seconds")
            if "require_output" in check:
                pattern = text(check["require_output"], item + ".require_output")
                try:
                    re.compile(pattern)
                except re.error as exc:
                    errors.append(item + ".require_output is not a valid regex: " + str(exc))
                if PINNED_COUNT.search(pattern):
                    warnings.append(item + ".require_output pins an exact count and will fail when tests are added; "
                                    "match any non-zero count instead, e.g. [1-9][0-9]* passed")

    for index, task in enumerate(data["tasks"]):
        label = "tasks[{}]".format(index)
        if not object_fields(task, task_fields, label, {"touches", "kind", "grade"} if version >= 3 else frozenset()):
            continue
        if "kind" in task and task["kind"] not in KINDS:
            errors.append(label + ".kind must be one of: " + ", ".join(KINDS))
        if "grade" in task and task["grade"] not in GRADES:
            errors.append(label + ".grade must be one of: " + ", ".join(GRADES))
        identifier = text(task["id"], label + ".id")
        meaningful(text(task["title"], label + ".title"), "title", label + ".title")
        for field in ("requirements", "acceptance_criteria", "depends_on", "completion_criteria", "verification"):
            items = text_list(task[field], label + "." + field,
                              field in {"requirements", "completion_criteria", "verification"})
            if field in MIN_LENGTH:
                for item in items:
                    meaningful(item, field, label + "." + field + " item")
        if version >= 3:
            checks(task["checks"], label + ".checks", task.get("kind") == "ui")
        if "touches" in task:
            for item in text_list(task["touches"], label + ".touches", True):
                if item and (item.startswith("/") or ".." in Path(item).parts):
                    errors.append(label + ".touches must be workspace-relative paths or globs without '..': " + item)
        if identifier in tasks:
            errors.append("Duplicate task ID: " + identifier)
        tasks[identifier] = task

    blockers = {}
    for index, blocker in enumerate(data["blockers"]):
        label = "blockers[{}]".format(index)
        if not object_fields(blocker, {"id", "question", "tasks"}, label):
            continue
        identifier = text(blocker["id"], label + ".id")
        meaningful(text(blocker["question"], label + ".question"), "question", label + ".question")
        blocked = text_list(blocker["tasks"], label + ".tasks", True)
        if identifier in blockers:
            errors.append("Duplicate blocker ID: " + identifier)
        blockers[identifier] = blocked
    if errors:
        return result

    owners = {}
    for req, criteria in requirements.items():
        for criterion in criteria:
            owners.setdefault(criterion, set()).add(req)
    for identifier, task in tasks.items():
        for req in task["requirements"]:
            if req not in requirements:
                errors.append(identifier + " references unknown requirement: " + req)
        for criterion in task["acceptance_criteria"]:
            if criterion not in owners:
                errors.append(identifier + " references unknown acceptance criterion: " + criterion)
            elif not owners[criterion].intersection(task["requirements"]):
                errors.append(identifier + " acceptance criterion belongs to another requirement: " + criterion)
        for dependency in task["depends_on"]:
            if dependency not in tasks:
                errors.append(identifier + " references unknown dependency: " + dependency)
    for req, criteria in requirements.items():
        for criterion in criteria:
            if not any(req in task["requirements"] and criterion in task["acceptance_criteria"]
                       for task in tasks.values()):
                errors.append("Uncovered acceptance criterion: " + req + " / " + criterion)
    for identifier, blocked in blockers.items():
        for task in blocked:
            if task not in tasks:
                errors.append(identifier + " blocks unknown task: " + task)
    if errors:
        return result
    dependents = {identifier: [] for identifier in tasks}
    degrees = {identifier: len(task["depends_on"]) for identifier, task in tasks.items()}
    for identifier, task in tasks.items():
        for dependency in task["depends_on"]:
            dependents[dependency].append(identifier)
    queue = deque(identifier for identifier in tasks if degrees[identifier] == 0)
    order = []
    while queue:
        identifier = queue.popleft()
        order.append(identifier)
        for dependent in dependents[identifier]:
            degrees[dependent] -= 1
            if degrees[dependent] == 0:
                queue.append(dependent)
    if len(order) != len(tasks):
        # Keep going so cross-check errors are reported together with the cycle.
        errors.append("Dependency cycle prevents ordering: " + ", ".join(i for i in tasks if degrees[i] > 0))

    # PRD cross-check (version 2): every PRD ID is planned or explicitly out of scope, and nothing is invented.
    if version >= 2 and prd_bytes is not None and prefixes:
        try:
            prd_text = prd_bytes.decode("utf-8")
        except UnicodeError as exc:
            errors.append("PRD is not UTF-8 text: " + str(exc))
            prd_text = ""
        pattern = re.compile(r"(?<![A-Za-z0-9-])(?:" + "|".join(map(re.escape, prefixes)) + r")-[A-Za-z0-9]+(?![A-Za-z0-9])")
        in_prd = set(pattern.findall(prd_text))
        planned = set(requirements) | set(owners)
        if not in_prd:
            errors.append("PRD contains no IDs with prefixes " + ", ".join(prefixes)
                          + "; set prd.id_prefixes to [] only if the PRD truly has no IDs")
        for identifier in sorted(in_prd - planned - set(out_of_scope)):
            errors.append("PRD ID missing from plan (add it or list it in prd.out_of_scope): " + identifier)
        for identifier in sorted(i for i in planned if pattern.fullmatch(i) and i not in in_prd):
            errors.append("Planned ID not found in PRD: " + identifier)
        for identifier in sorted(set(out_of_scope)):
            if identifier not in in_prd:
                errors.append("prd.out_of_scope ID not found in PRD: " + identifier)
            if identifier in planned:
                errors.append("ID is both planned and out of scope: " + identifier)
    elif version >= 2 and not prefixes:
        warnings.append("prd.id_prefixes is empty: PRD IDs were not cross-checked")

    # Markdown plan cross-check: same TASK set, and each section names its REQ/AC and dependencies.
    if plan_path is not None:
        try:
            markdown = Path(plan_path).read_text(encoding="utf-8")
        except (OSError, UnicodeError) as exc:
            errors.append("Cannot read plan Markdown: " + str(exc))
            markdown = None
        if markdown is not None:
            headed = set(re.findall(r"^#{2,6}\s+(TASK-[A-Za-z0-9-]*[A-Za-z0-9])", markdown, re.M))
            for identifier in sorted(set(tasks) - headed):
                errors.append("Task missing from plan Markdown: " + identifier)
            for identifier in sorted(headed - set(tasks)):
                errors.append("Plan Markdown task not in manifest: " + identifier)
            for identifier, task in tasks.items():
                section = section_text(markdown, identifier)
                if section is None:
                    continue
                body = section.split("\n", 1)[1] if "\n" in section else ""
                for ref in task["requirements"] + task["acceptance_criteria"] + task["depends_on"]:
                    if not re.search(r"(?<![A-Za-z0-9-])" + re.escape(ref) + r"(?![A-Za-z0-9])", body):
                        errors.append(identifier + " section in plan Markdown does not mention " + ref)
    if errors:
        return result


    # `touches` narrows what makes a task's evidence stale. That helps neither a task without checks (no evidence)
    # nor a last task (no task with checks depends on it): the executor judges that one against the whole workspace.
    last = set(i for i in tasks if not any(tasks[d].get("checks") for d in dependents[i]))
    unscoped = [identifier for identifier in order if version >= 3 and tasks[identifier].get("checks")
                and not tasks[identifier].get("touches") and identifier not in last]
    if unscoped:
        warnings.append("no touches, so evidence goes stale on any workspace change (list the paths each task creates "
                        "or edits to re-verify only what changed): " + ", ".join(unscoped))
    blocked_tasks = set(task for blocked in blockers.values() for task in blocked)
    queue = deque(blocked_tasks)
    while queue:
        for dependent in dependents[queue.popleft()]:
            if dependent not in blocked_tasks:
                blocked_tasks.add(dependent)
                queue.append(dependent)
    # Parallel candidates: same dependency depth, no ancestor relation, all declare `touches`, pairwise disjoint.
    depth = {}
    for identifier in order:
        depth[identifier] = 1 + max((depth[d] for d in tasks[identifier]["depends_on"]), default=-1)
    levels = {}
    for identifier in order:
        if identifier not in blocked_tasks:
            levels.setdefault(depth[identifier], []).append(identifier)
    parallel_groups = []
    for level in sorted(levels):
        free = [i for i in levels[level] if tasks[i].get("touches")]
        groups = []
        for identifier in free:
            for group in groups:
                if not any(touches_overlap(tasks[identifier]["touches"], tasks[other]["touches"]) for other in group):
                    group.append(identifier)
                    break
            else:
                groups.append([identifier])
        parallel_groups += [group for group in groups if len(group) > 1]
    result.update(valid=True, topological_order=order, parallel_groups=parallel_groups,
                  blocked_tasks=[i for i in order if i in blocked_tasks],
                  currently_available_tasks=[i for i in order if not tasks[i]["depends_on"] and i not in blocked_tasks])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", help="Path to a .tasks.json file")
    parser.add_argument("--plan", help="Plan Markdown to cross-check against the manifest")
    parser.add_argument("--require-unblocked", action="store_true")
    args = parser.parse_args()
    result = validate(args.manifest, args.plan)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    if not result["valid"]:
        return 1
    if args.require_unblocked and result["blocked_tasks"]:
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

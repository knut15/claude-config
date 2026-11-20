#!/usr/bin/env python3
"""PreToolUse guard for the read-only reviewer agent: deny Bash commands that are shaped like writes.

Wired from ~/.claude/agents/reviewer.md (frontmatter hooks), so it sees every Bash call of that agent. With
`--only-agent NAME` it acts only when the hook input's agent_type is NAME or ends with ":NAME"; a plugin can then
register it for all Bash calls (plugin agents ignore frontmatter hooks).

It filters the command text; it is not a sandbox. Programs a reviewer may run (tests, linters, project scripts,
interpreters) can still write files, and a command built from variables is not seen. The lead therefore also
compares `git status --porcelain` before and after a review (product-workflow references/team-mode.md).
  Allowed: reading and searching, read-only git/gh subcommands, running tests, linters, type checks and builds.
  Denied:  redirection into files, file-changing programs, in-place editors, git/gh subcommands outside a
           read-only list, package installs, fix/write/update flags and scripts, shells fed from stdin, inline
           interpreter code that writes files or spawns processes.
Python 3 standard library only. Fails open on internal errors (reported), like plan_gate.py.
"""
import json
import os
import re
import shlex
import sys

PUNCT = set("();<>|&")
REDIR_OUT = re.compile(r"^(&>>?|>>?|>&|>\||<>)$")
REDIR_IN = re.compile(r"^(<|<<|<<<|<&)$")
SAFE_TARGETS = {"/dev/null", "/dev/stdout", "/dev/stderr", "/dev/tty"}
ASSIGNMENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
KEYWORDS = {"do", "then", "else", "elif", "if", "while", "until", "!", "{", "}", "fi", "done", "esac"}
WRAPPERS = {"command", "builtin", "exec", "time", "nice", "nohup", "env", "timeout", "gtimeout"}
DENY_PROGRAMS = {
    "rm", "rmdir", "mv", "cp", "mkdir", "touch", "chmod", "chown", "chgrp", "ln", "tee", "dd", "truncate", "patch",
    "rsync", "scp", "install", "unlink", "shred", "sudo", "wget", "brew", "apt", "apt-get", "ditto", "trash",
}
READERS = {  # their arguments are search text or file names, so fix/write flag names in them are not flags
    "grep", "rg", "egrep", "fgrep", "ag", "ack", "cat", "head", "tail", "echo", "printf", "ls", "wc", "sort", "uniq",
    "cut", "tr", "jq", "diff", "git", "less", "more", "bat", "stat", "file", "basename", "dirname", "realpath",
    "which", "type", "test", "[",
}
GIT_READ = {
    "diff", "log", "show", "status", "ls-files", "ls-tree", "blame", "grep", "rev-parse", "rev-list", "cat-file",
    "describe", "shortlog", "merge-base", "name-rev", "for-each-ref", "show-ref", "check-ignore", "diff-tree",
    "whatchanged", "count-objects", "var", "version", "help", "show-branch", "cherry", "range-diff", "annotate",
}
GIT_VALUE_OPTS = {"-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path"}
BRANCH_MUTATE = {"-d", "-D", "-m", "-M", "-c", "-C", "-f", "-u", "--delete", "--move", "--copy", "--force",
                 "--set-upstream-to", "--unset-upstream", "--edit-description", "--track", "--no-track"}
BRANCH_LIST = {"--list", "-l", "--contains", "--no-contains", "--merged", "--no-merged", "--points-at", "-a", "-r",
               "--all", "--remotes", "--show-current", "-v", "-vv", "--verbose"}
GH_READ = {("pr", "view"), ("pr", "diff"), ("pr", "list"), ("pr", "checks"), ("pr", "status"), ("issue", "view"),
           ("issue", "list"), ("issue", "status"), ("run", "view"), ("run", "list"), ("repo", "view"),
           ("release", "view"), ("release", "list"), ("workflow", "view"), ("workflow", "list"), ("auth", "status")}
PACKAGE_MANAGERS = {"npm", "pnpm", "yarn", "bun"}
PM_DENY = {"install", "i", "add", "remove", "rm", "uninstall", "un", "update", "up", "upgrade", "link", "unlink",
           "publish", "dedupe", "prune", "ci", "init", "create", "dlx", "import", "rebuild", "pack", "version", "set",
           "cache", "store", "patch", "patch-commit"}
WRITING_SCRIPT = re.compile(r"(^|[:_-])(fix|format|fmt|write|codegen|generate|migrate|seed|deploy|release|publish|clean)($|[:_-])")
FIX_FLAGS = {"--fix", "--write", "--update-snapshots", "--updateSnapshot", "--update-snapshot", "--in-place"}
SNAPSHOT_TOOLS = {"jest", "vitest", "playwright"}
FORMATTERS = {"black", "isort", "gofmt", "rustfmt", "autopep8", "yapf"}
CHECK_FLAGS = {"--check", "--diff", "-l", "-d", "--check-only"}
INTERPRETERS = {"python", "python3", "node", "ruby", "perl", "php", "deno", "bun"}
SHELLS = {"sh", "bash", "zsh", "dash", "ksh"}
CODE_WRITE = re.compile(
    r"open\([^)]*,\s*(mode\s*=\s*)?['\"][wax+]|write_text|write_bytes|\.writelines\(|os\.(remove|unlink|rename|replace"
    r"|makedirs|mkdir|rmdir|system|popen|exec)|shutil\.|\.unlink\(|\.mkdir\(|\.touch\(|\.rename\(|subprocess"
    r"|child_process|execSync|spawnSync|\bspawn\(|\bexec\(|writeFile|appendFile|createWriteStream"
    r"|\bfs\.(write|append|rm|unlink|rename|mkdir|copyFile|cp|truncate)|File\.(write|open|delete)|file_put_contents"
    r"|Deno\.(write|remove|mkdir|rename)")
AWK_WRITE = re.compile(r"print[^;}\n]*>>?|system\(")
HEREDOC = re.compile(r"(?<!<)<<(?!<)-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")


class Denied(Exception):
    pass


def strip_heredocs(command):
    """Remove here-document bodies (returned separately) so their text is not parsed as shell words."""
    lines, kept, bodies, index = command.split("\n"), [], [], 0
    while index < len(lines):
        line = lines[index]
        kept.append(line)
        index += 1
        for match in HEREDOC.finditer(line):
            body = []
            while index < len(lines) and lines[index].strip() != match.group(2):
                body.append(lines[index])
                index += 1
            index += 1  # the delimiter line
            bodies.append("\n".join(body))
    return "\n".join(kept), bodies


def substitutions(command):
    """Inner text of every $(...) and `...`, quoted or not (a literal one only costs a harmless extra check)."""
    found, index = [], 0
    while True:
        start = command.find("$(", index)
        if start < 0:
            break
        depth, end = 1, start + 2
        while end < len(command) and depth:
            depth += {"(": 1, ")": -1}.get(command[end], 0)
            end += 1
        found.append(command[start + 2:end - 1 if depth == 0 else end])
        index = start + 2
    found += re.findall(r"`([^`]*)`", command)
    return found


def words(command):
    lex = shlex.shlex(command.replace("`", " ; ").replace("\n", " ; "), posix=True, punctuation_chars=True)
    lex.whitespace_split = True
    lex.commenters = ""
    return list(lex)


def check_git(args):
    index, sub = 0, None
    while index < len(args):
        arg = args[index]
        if arg in GIT_VALUE_OPTS:
            index += 2
            continue
        if arg.startswith("-"):
            index += 1
            continue
        sub = arg
        break
    if sub is None:
        return
    rest = args[index + 1:]
    if any(a == "--output" or a.startswith("--output=") for a in rest):
        raise Denied("git --output writes a file")
    positional = [a for a in rest if not a.startswith("-")]
    if sub in GIT_READ:
        return
    if sub == "branch":
        if BRANCH_MUTATE.intersection(rest) or (positional and not BRANCH_LIST.intersection(rest)):
            raise Denied("git branch may only list branches")
        return
    if sub == "tag":
        if {"-d", "-a", "-s", "-f", "-m", "--delete"}.intersection(rest) \
                or (positional and not {"-l", "--list", "--contains", "--points-at", "-n"}.intersection(rest)):
            raise Denied("git tag may only list tags")
        return
    if sub == "stash" and positional[:1] in (["list"], ["show"]):
        return
    if sub == "worktree" and positional[:1] == ["list"]:
        return
    if sub == "remote" and (not positional or positional[0] in ("show", "get-url")):
        return
    if sub == "reflog" and (not positional or positional[0] == "show"):
        return
    if sub == "config" and ({"--get", "--get-all", "--get-regexp", "--list", "-l"}.intersection(rest) or len(positional) <= 1):
        return
    raise Denied("git {} is not a read-only git subcommand".format(sub))


def check_gh(args):
    positional = [a for a in args if not a.startswith("-")]
    if positional[:1] == ["api"]:
        if any(a in ("-X", "--method", "-f", "-F", "--field", "--raw-field", "--input") or a.startswith(("--method=", "--field=", "--raw-field=", "--input=")) for a in args):
            raise Denied("gh api with a method or fields can change remote state")
        return
    if positional and tuple(positional[:2]) not in GH_READ and positional[0] not in ("search", "status", "help", "version"):
        raise Denied("gh {} is not a read-only gh command".format(" ".join(positional[:2])))


def check_simple(tokens, depth):
    """One simple command (no operators)."""
    tokens = [t for t in tokens if t != ""]
    while tokens and (ASSIGNMENT.match(tokens[0]) or tokens[0] in KEYWORDS):
        tokens.pop(0)
    while tokens and os.path.basename(tokens[0]) in WRAPPERS:
        wrapper = os.path.basename(tokens.pop(0))
        while tokens and (tokens[0].startswith("-") or ASSIGNMENT.match(tokens[0])
                          or (wrapper in ("timeout", "gtimeout", "nice") and re.match(r"^[0-9.]+[smhd]?$", tokens[0]))):
            tokens.pop(0)
    if not tokens:
        return
    program, args = os.path.basename(tokens[0]), tokens[1:]
    if program in DENY_PROGRAMS:
        raise Denied("{} changes files or the system".format(program))
    if program not in READERS:
        for flag in args:
            if flag in FIX_FLAGS or flag.split("=", 1)[0] in FIX_FLAGS:
                raise Denied("{} rewrites files".format(flag))
        if "-u" in args and SNAPSHOT_TOOLS.intersection([program] + args):
            raise Denied("-u updates snapshots")
    if program in ("sed", "perl", "ruby") and any(re.match(r"^-[A-Za-z]*i", a) or a.startswith("--in-place") for a in args):
        raise Denied("{} in-place edit".format(program))
    if program == "git":
        check_git(args)
    elif program == "gh":
        check_gh(args)
    elif program in PACKAGE_MANAGERS or program in ("npx", "bunx"):
        positional = [a for a in args if not a.startswith("-")]
        sub = positional[0] if positional else None
        if "-u" in args or "--update" in args:
            raise Denied("-u/--update updates snapshots or dependencies")
        if program in PACKAGE_MANAGERS:
            if sub in PM_DENY or (sub is None and program == "yarn") or (sub == "audit" and "fix" in args):
                raise Denied("{} {} changes dependencies or files".format(program, sub or "(install)"))
            script = positional[1] if sub in ("run", "run-script") and len(positional) > 1 else sub
            if script and WRITING_SCRIPT.search(script):
                raise Denied("script '{}' looks like it rewrites files or publishes".format(script))
    elif program in ("pip", "pip3", "uv", "poetry", "pipx") and {"install", "uninstall", "add", "remove", "sync", "lock", "update"}.intersection(args):
        raise Denied("{} changes the environment".format(program))
    elif program == "go" and args[:1] and args[0] in ("get", "fmt", "generate", "install", "mod", "clean", "fix", "work"):
        raise Denied("go {} changes files".format(args[0]))
    elif program == "cargo" and args[:1] and args[0] in ("add", "install", "update", "fix", "fmt", "clean", "new", "init", "publish", "remove"):
        raise Denied("cargo {} changes files".format(args[0]))
    elif program in FORMATTERS and ("-w" in args or not CHECK_FLAGS.intersection(args)):
        raise Denied("{} rewrites files unless run with a check/diff flag".format(program))
    elif program == "ruff" and args[:1] == ["format"] and not CHECK_FLAGS.intersection(args):
        raise Denied("ruff format rewrites files unless run with --check or --diff")
    elif program == "curl":
        if any(a in ("-o", "-O", "--output", "--remote-name", "-T", "--upload-file", "-d", "-F", "--form")
               or a.startswith(("--data", "--output=", "--form=")) for a in args):
            raise Denied("curl writes a file or sends data")
        for index, arg in enumerate(args):
            if arg in ("-X", "--request") and index + 1 < len(args) and args[index + 1].upper() not in ("GET", "HEAD"):
                raise Denied("curl {} changes remote state".format(args[index + 1]))
    elif program == "find":
        if "-delete" in args:
            raise Denied("find -delete")
        for index, arg in enumerate(args):
            if arg in ("-exec", "-execdir", "-ok", "-okdir"):
                sub = []
                for item in args[index + 1:]:
                    if item in (";", "+"):
                        break
                    sub.append(item)
                check_simple(sub, depth)
    elif program == "xargs":
        index = 0
        while index < len(args) and args[index].startswith("-"):
            index += 2 if args[index] in ("-I", "-n", "-P", "-L", "-s", "-d", "-E", "-a", "-J", "-R") else 1
        check_simple(args[index:], depth)
    elif program in SHELLS:
        if "-c" in args:
            check_command(" ".join(args[args.index("-c") + 1:args.index("-c") + 2]), depth + 1)
        elif not [a for a in args if not a.startswith("-")]:
            raise Denied("{} reading commands from stdin cannot be inspected".format(program))
    elif program == "eval":
        check_command(" ".join(args), depth + 1)
    elif program in ("awk", "gawk", "mawk") and any(AWK_WRITE.search(a) for a in args):
        raise Denied("awk program writes a file or runs a command")
    if program in ("python", "python3") and "-m" in args[:-1]:  # python3 -m pip install ... is pip
        module = args.index("-m") + 1
        if args[module] in ("pip", "uv", "poetry", "black", "isort", "ruff"):
            check_simple(args[module:], depth)
    if program in INTERPRETERS:
        for index, arg in enumerate(args[:-1]):
            if (re.match(r"^-[A-Za-z]*[ce]$", arg) or arg in ("--eval", "-p", "--print", "-r")) and CODE_WRITE.search(args[index + 1]):
                raise Denied("inline {} code writes files or spawns a process".format(program))


def check_command(command, depth=0):
    if depth > 4:
        raise Denied("command nesting is too deep to inspect")
    stripped, bodies = strip_heredocs(command)
    for body in bodies:
        if CODE_WRITE.search(body):
            raise Denied("here-document code writes files or spawns a process")
    for inner in substitutions(stripped):
        check_command(inner, depth + 1)
    try:
        tokens = words(stripped)
    except ValueError as exc:
        raise Denied("cannot parse the command ({}); use a simpler command".format(exc))
    current, index = [], 0
    while index < len(tokens):
        token = tokens[index]
        index += 1
        if not (token and set(token) <= PUNCT):
            current.append(token)
            continue
        target = tokens[index] if index < len(tokens) else ""
        if REDIR_IN.match(token):
            index += 1  # its operand is a file name, delimiter or string, not a command word
            continue
        if not REDIR_OUT.match(token):  # |, &&, ;, (, ) and mixed forms end the current simple command
            check_simple(current, depth)
            current = []
            if ">" not in token or token.endswith("("):
                continue
        fd_copy = token.endswith(">&") and (target.isdigit() or target == "-")
        if not (fd_copy or target in SAFE_TARGETS):
            raise Denied("output redirection into {}".format(target or "a file"))
        index += 1  # skip the redirection target
    check_simple(current, depth)


def main():
    data = json.loads(sys.stdin.read() or "{}")
    if "--only-agent" in sys.argv:
        wanted = sys.argv[sys.argv.index("--only-agent") + 1]
        agent = str(data.get("agent_type") or "")
        if agent != wanted and not agent.endswith(":" + wanted):
            return
    if data.get("tool_name") not in (None, "Bash"):
        return
    command = (data.get("tool_input") or {}).get("command")
    if not isinstance(command, str) or not command.strip():
        return
    try:
        check_command(command)
    except Denied as reason:
        print(json.dumps({"hookSpecificOutput": {
            "hookEventName": "PreToolUse", "permissionDecision": "deny",
            "permissionDecisionReason": (
                "Reviewer is read-only: {}. Do not write, move or delete files, change git state, install packages "
                "or use fix/write/update flags, and do not work around this (other tools, interpreters, temp "
                "copies). Read and run checks only; put findings in your report.".format(reason))}}))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:  # fail open, but say so
        print(json.dumps({"systemMessage": "reviewer bash guard error (command allowed): {}".format(exc)}))
    sys.exit(0)

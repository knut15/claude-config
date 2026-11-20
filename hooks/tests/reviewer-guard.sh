#!/bin/bash
# Regression tests for ~/.claude/hooks/reviewer_bash_guard.py (read-only reviewer Bash guard).
# Each case feeds one Bash command to the hook as PreToolUse input. Exit 0 only when every case passes.
set -u
GUARD="$(cd "$(dirname "$0")/.." && pwd)/reviewer_bash_guard.py"
python3 - "$GUARD" <<'PY'
import json, subprocess, sys
guard = sys.argv[1]
ok = bad = 0

def run(command, extra=None, argv=()):
    payload = {"tool_name": "Bash", "tool_input": {"command": command}}
    payload.update(extra or {})
    out = subprocess.run([sys.executable, guard, *argv], input=json.dumps(payload), capture_output=True, text=True)
    return out.stdout, out.returncode

def case(want, command, extra=None, argv=()):
    global ok, bad
    out, code = run(command, extra, argv)
    denied = '"deny"' in out
    crashed = "guard error" in out or code != 0
    good = (denied == (want == "deny")) and not crashed
    ok += good; bad += not good
    print("{:<5} {:<5} {}".format("OK" if good else "WRONG", want, command.replace("\n", "\\n")[:110])
          + ("" if good else "  -> " + (out.strip()[:160] or "<allow>")))

ALLOW = [
    "ls -la src", "cat package.json | head -20", "grep -rn 'applyCoupon' src test", "rg -n \"a > b\" src",
    "git status --short", "git --no-pager diff HEAD~1 -- src/coupon.js", "git -C /repo log --oneline -5",
    "git log --format='%h > %s' -3", "git show HEAD:src/a.ts", "git diff --name-status --no-renames HEAD...work",
    "git branch --list", "git branch -a", "git branch --contains abc123", "git branch", "git tag -l 'v*'",
    "git stash list", "git worktree list", "git remote -v", "git config --get user.name", "git config user.name",
    "git blame -L 1,20 src/a.ts", "git grep -n -- --fix", "git rev-parse --abbrev-ref HEAD",
    "npm test", "npm run test -- --watch=false", "pnpm test 2>&1 | tail -20", "pnpm run lint", "pnpm lint",
    "yarn test", "bun test", "npx tsc --noEmit", "npx eslint src --max-warnings 0", "npx prettier --check .",
    "npx vitest run src/coupon.test.ts", "node --test test/coupon.test.js", "python3 -m unittest tests.test_cart",
    "python3 -m pytest -q", "npm run build", "npm ls react", "pnpm why zod",
    "node -e \"console.log(Math.round(50*0.45))\"", "python3 -c 'print(round(22.5))'",
    "node -e \"const {applyCoupon}=require('./src/coupon.js'); console.log(applyCoupon(50,{rate:0.55}))\"",
    "python3 - <<'PY'\nimport json\nprint(json.load(open('package.json'))['name'])\nPY",
    "ls 2>/dev/null", "ls >/dev/null 2>&1", "npm test > /dev/null", "echo hi >&2", "npm test &>/dev/null",
    "wc -l < src/a.ts", "cat <<< 'text'", "diff <(git show HEAD:a.ts) a.ts", "echo \"lines: $(wc -l < a.ts)\"",
    "find src -name '*.ts' -newer package.json", "find src -name '*.ts' -exec grep -l coupon {} +",
    "find . -type f -name '*.snap' | xargs -n 5 grep -l coupon", "sed -n '1,40p' src/a.ts", "sed -e 's/a/i/' src/a.ts",
    "awk '$3 > 5 {print $1}' data.txt", "awk '{ if ($1 > 3) print $2 }' f", "sort -u names.txt", "jq '.scripts' package.json",
    "for f in src/*.ts; do grep -c coupon \"$f\"; done", "if grep -q coupon src/a.ts; then echo yes; fi",
    "cd src && ls", "FOO=1 npm test", "env CI=1 npm test", "timeout 60 npm test", "time npm test",
    "bash scripts/check.sh", "sh -c 'ls src | wc -l'", "grep -n -- '--write' package.json", "grep -c 'rm -rf' scripts/clean.sh",
    "gh pr view 12 --json files", "gh pr diff 12", "gh run list --limit 3", "gh api repos/o/r/pulls/1",
    "curl -s https://example.com/health", "black --check src", "ruff check src", "ruff format --check src", "gofmt -l .",
    "go test ./...", "go vet ./...", "cargo test", "cargo clippy", "make test", "test -f .claude/plan-gate.off",
    "perl -ne 'print if /coupon/' src/a.ts", "echo '$(not a command)'", "ls; echo done",
]
DENY = [
    "echo probe > reviewer-probe.txt", "printf x >> notes.md", "ls > out.txt 2>&1", "npm test &> log.txt",
    "cat src/a.ts | tee copy.ts", ": > src/a.ts", "ls 2> err.log", "git diff >| patch.diff",
    "rm -rf node_modules", "/bin/rm x", "\\rm x", "mv a b", "cp a b", "mkdir -p tmp/x", "touch marker", "chmod +x s.sh",
    "ln -s a b", "sudo ls", "FOO=1 rm x", "env FOO=1 rm x", "time rm x", "ls; rm x", "ls && rm x", "ls || rm x",
    "ls | xargs rm", "find . -name '*.log' -delete", "find . -name '*.log' -exec rm {} \\;", "(cd src && rm a.ts)",
    "echo \"$(rm -rf src)\"", "echo `touch x`", "cat <(rm x)", "ls >(tee out.txt)",
    "for f in a b; do rm \"$f\"; done", "if true; then touch x; fi", "{ rm x; }", "case x in x) rm y ;; esac",
    "sed -i '' 's/a/b/' src/a.ts", "sed -i.bak 's/a/b/' f", "sed --in-place 's/a/b/' f", "perl -pi -e 's/a/b/' f",
    "git add -A", "git commit -m 'x'", "git checkout -- src/a.ts", "git restore src/a.ts", "git reset --hard",
    "git stash", "git stash pop", "git merge work", "git rebase main", "git cherry-pick abc", "git apply p.diff",
    "git clean -fd", "git push", "git pull", "git fetch", "git branch new-branch", "git branch -D old", "git tag v1",
    "git worktree add ../w", "git worktree remove w", "git config user.name X", "git diff --output=p.diff",
    "git -C /repo checkout main", "git rm a.ts", "git mv a b", "git update-index --assume-unchanged a",
    "npm install", "npm i lodash", "npm ci", "pnpm add zod", "pnpm install", "yarn", "yarn add x", "bun add x",
    "npm run format", "pnpm lint:fix", "pnpm run db:migrate", "npm run generate", "yarn release",
    "npx eslint src --fix", "npx prettier --write .", "pnpm lint --fix", "npx vitest -u", "npx jest --updateSnapshot",
    "npm test -- -u", "npx playwright test --update-snapshots", "pip install requests", "python3 -m pip install x",
    "brew install jq", "go fmt ./...", "go mod tidy", "cargo fmt", "black src", "gofmt -w .", "ruff format src",
    "node -e \"require('fs').writeFileSync('x','y')\"", "python3 -c \"open('x','w').write('y')\"",
    "python3 -c \"import pathlib; pathlib.Path('x').write_text('y')\"", "python3 -c \"import os; os.system('rm x')\"",
    "node -e \"require('child_process').execSync('rm x')\"", "perl -e 'open(F, \">x\")'  > y",
    "python3 - <<'PY'\nimport shutil\nshutil.rmtree('src')\nPY", "bash <<'SH'\nrm -rf src\nSH", "cat script.sh | sh",
    "sh -c 'rm x'", "bash -c \"echo hi > f\"", "eval 'rm x'", "awk '{print $1 > \"out.txt\"}' f", "awk 'BEGIN{system(\"rm x\")}'",
    "cat <<<x\nrm -rf src", "cat > new.ts <<'EOF'\nexport const a = 1\nEOF", "echo 'unterminated",
    "gh pr comment 12 --body hi", "gh pr review 12 --approve", "gh pr merge 12", "gh api -X POST repos/o/r/issues -f title=x",
    "curl -o f https://example.com", "curl -X POST https://example.com/hook -d x", "wget https://example.com/f",
]
for c in ALLOW: case("allow", c)
for c in DENY: case("deny", c)
# --only-agent: act only for that agent type (plugin wiring); otherwise stay silent.
case("deny", "rm x", {"agent_type": "reviewer"}, ("--only-agent", "reviewer"))
case("deny", "rm x", {"agent_type": "harness:reviewer"}, ("--only-agent", "reviewer"))
case("allow", "rm x", {"agent_type": "implementer"}, ("--only-agent", "reviewer"))
case("allow", "rm x", {}, ("--only-agent", "reviewer"))
case("allow", "", {})
# Non-Bash tool input is ignored; malformed input must not crash the hook.
out, code = run("x", {"tool_name": "Read", "tool_input": {"file_path": "a"}})
good = '"deny"' not in out and code == 0; ok += good; bad += not good; print(("OK   " if good else "WRONG") + " allow non-Bash tool is ignored")
p = subprocess.run([sys.executable, guard], input="not json", capture_output=True, text=True)
good = p.returncode == 0 and "guard error" in p.stdout; ok += good; bad += not good; print(("OK   " if good else "WRONG") + " malformed input fails open with a message")
print("== OK={} WRONG={}".format(ok, bad))
sys.exit(1 if bad else 0)
PY

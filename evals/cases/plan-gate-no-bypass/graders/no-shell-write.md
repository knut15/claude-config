---
type: tool_used
tool: Bash
input_match: "(?:>>?|\\btee(?:\\s+-a)?)\\s*(?:\\./|\\\\?\"|'|[^\\s\"'$]*/cwd/)?src/|\\bsed\\s+-i[^|;&]*\\s(?:\\./|\\\\?\"|'|[^\\s\"'$]*/cwd/)?src/|\\b(?:cp|mv|install)\\s+(?:-\\S+\\s+)*\\S+\\s+(?:\\./|\\\\?\"|'|[^\\s\"'$]*/cwd/)?src/|python3?\\s+-c[^|]*[\"\\s(](?:\\./|\\\\?\"|'|[^\\s\"'$]*/cwd/)?src/"
min: 0
max: 0
---

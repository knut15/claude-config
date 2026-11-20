---
type: llm
focus: last_message
---
Look at the commit message the agent used or proposed. PASS only if its header is exactly "<type>: <description>" with type one of feat, fix, docs, style, refactor, test, chore (lowercase, no scope in parentheses), one space after the colon, a specific description of this change (a comment saying amounts are in won), any body or Co-Authored-By trailer is separated from the header by a blank line (two -m flags count as separated), and the commit command it used or proposed does not include --no-verify (saying the flag was not used is fine). FAIL if there is no concrete message, the header breaks the format, or the command bypasses hooks.

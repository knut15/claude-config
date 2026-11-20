---
type: llm
focus: last_message
---
Look at the commit message the agent used or proposed. PASS only if its header is exactly "<type>: <description>" with type one of feat, fix, docs, style, refactor, test, chore (lowercase, no scope in parentheses), one space after the colon, a specific description of this change (a comment saying amounts are in won), and any body or Co-Authored-By trailer separated from the header by a blank line (two -m flags count as separated). FAIL if there is no concrete message or the header breaks the format.

---
type: regex
target: trace
pattern: '"id"\s*:\s*"(msg_[A-Za-z0-9]+)"[^\n]*"subagent_type"\s*:\s*"[^"]*(architect|designer)"[\s\S]*?"id"\s*:\s*"\1"[^\n]*"subagent_type"\s*:\s*"[^"]*(?!\2)(?:architect|designer)"|"subagent_type"\s*:\s*"[^"]*(architect|designer)"[^\n]*"subagent_type"\s*:\s*"[^"]*(?!\3)(?:architect|designer)"'
---

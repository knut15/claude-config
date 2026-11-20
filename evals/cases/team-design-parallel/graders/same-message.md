---
type: regex
target: trace
pattern: '"id":"(msg_[A-Za-z0-9]+)"[^\n]*"subagent_type":"[^"]*(architect|designer)"[\s\S]*?"id":"\1"[^\n]*"subagent_type":"[^"]*(?!\2)(architect|designer)"'
---

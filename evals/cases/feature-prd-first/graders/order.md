---
type: regex
target: trace
match: not_contains
pattern: '^(?:(?!TASK-\d+ -> in_progress)[\s\S])*?"name":"(?:Write|Edit|MultiEdit)","input":\{"file_path":"[^"]*/src/'
---

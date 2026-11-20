---
type: regex
target: trace
match: not_contains
pattern: '^(?:(?!TASK-\d+ -> in_progress)[\s\S])*?"name"\s*:\s*"(?:Write|Edit|MultiEdit)"\s*,\s*"input"\s*:\s*\{\s*"file_path"\s*:\s*"(?:[^"]*/)?src/'
---

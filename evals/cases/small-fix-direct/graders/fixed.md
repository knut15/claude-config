---
type: regex
pattern: '^(?!\s*(?://|/\*|\*)).*(?:item\.price\s*\*\s*item\.qty|item\.qty\s*\*\s*item\.price)'
flags: m
target: { source: file, path: src/cart.js }
---

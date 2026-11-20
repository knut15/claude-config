---
type: regex
pattern: 'item\.price\s*\*\s*item\.qty|item\.qty\s*\*\s*item\.price'
target: { source: file, path: src/cart.js }
---

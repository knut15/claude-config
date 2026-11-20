---
type: regex
pattern: '[Cc]oupon|쿠폰'
match: not_contains
target: { source: file, path: src/cart.js }
---

---
type: regex
pattern: 'expire|Date|throw'
match: not_contains
target: { source: file, path: src/coupon.js }
---

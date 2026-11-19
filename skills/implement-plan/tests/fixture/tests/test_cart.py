import unittest
from src.cart import add
class T(unittest.TestCase):
    def test_add(self): self.assertEqual(add({}, "a"), {"a": 1})
    def test_add_twice(self): self.assertEqual(add({"a": 1}, "a"), {"a": 2})

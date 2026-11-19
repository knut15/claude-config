import unittest
from src.cart import change
class T(unittest.TestCase):
    def test_zero_removes(self): self.assertEqual(change({"a": 2}, "a", 0), {})

"""Acceptance tests for the synthetic review fixture."""

import unittest

from clamp import clamp


class ClampTests(unittest.TestCase):
    def test_below_lower(self):
        self.assertEqual(clamp(-1, 0, 10), 0)

    def test_inside_interval(self):
        self.assertEqual(clamp(4, 0, 10), 4)

    def test_above_upper(self):
        self.assertEqual(clamp(11, 0, 10), 10)

    def test_exact_lower_bound(self):
        self.assertEqual(clamp(-5, -5, 5), -5)

    def test_exact_upper_bound(self):
        self.assertEqual(clamp(5, -5, 5), 5)

    def test_equal_bounds(self):
        self.assertEqual(clamp(8, 2, 2), 2)

    def test_reversed_bounds(self):
        with self.assertRaises(ValueError):
            clamp(3, 5, 1)


if __name__ == '__main__':
    unittest.main()

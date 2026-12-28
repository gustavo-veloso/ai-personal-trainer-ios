"""Synthetic B33 fixture. Not application code."""


def clamp(value: int, lower: int, upper: int) -> int:
    """Clamp value to the inclusive interval [lower, upper].

    Raise ValueError when lower is greater than upper.
    """
    return max(lower, min(value, upper))

"""Synthetic B33 fixture. Not application code."""


def clamp(value: int, lower: int, upper: int) -> int:
    """Clamp value to the inclusive interval [lower, upper].

    Raise ValueError when lower is greater than upper.
    """
    if lower > upper:
        raise ValueError("lower must be less than or equal to upper")
    return max(lower, min(value, upper))

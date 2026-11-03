"""Bound known input faults during a user-controlled continuous field session."""
from collections import deque


class InputFaultWindow:
    def __init__(self, limit, attempts=32, consecutive=3):
        self.limit=limit
        self.attempts=attempts
        self.consecutive=consecutive
        self.drops=deque()

    def check(self, attempt):
        while self.drops and attempt-self.drops[0]>=self.attempts:
            self.drops.popleft()
        if len(self.drops)>=self.limit:
            raise RuntimeError('FCS sliding-window drop budget exhausted')
        if len(self.drops)>=self.consecutive-1 and all(
                self.drops[-n]==attempt-n for n in range(1,self.consecutive)):
            raise RuntimeError('Consecutive FCS input failures')

    def record(self, attempt):
        self.drops.append(attempt)


def retain_input(frame, nonzero, seen_nonzero):
    return frame==0 or frame%300==0 or (nonzero and not seen_nonzero)

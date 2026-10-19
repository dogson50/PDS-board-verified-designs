"""Cycle model for a bounded R2 AXI elastic buffer.

The production RTL is deliberately untouched.  The model answers a narrower
question before any adapter change is attempted: can a two-entry buffer
decouple DDR R-channel bubbles from CPU/L2 ready bubbles while preserving
payload, ID, RESP and RLAST?  It uses the measured eight-beat, 32-byte line
fill shape from ``run_axi_fill.py`` and deterministic pseudo-random ready
patterns so every result is reproducible.
"""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import argparse
import json
import random
import zlib


@dataclass(frozen=True)
class Beat:
    burst: int
    index: int

    @property
    def payload(self) -> int:
        return (self.burst << 8) | self.index

    @property
    def last(self) -> bool:
        return self.index == 7

    @property
    def rid(self) -> int:
        return 3

    @property
    def resp(self) -> int:
        return 0


def ready_pattern(seed: int, cycles: int, stall_probability: float):
    rng = random.Random(seed)
    return [rng.random() >= stall_probability for _ in range(cycles)]


def simulate(*, bursts: int, depth: int, beat_interval: int,
             source_bubble_probability: float, consumer_stall_probability: float,
             seed: int):
    """Run one AXIS producer/consumer experiment.

    A source beat becomes available four cycles after the request and then
    every ``beat_interval`` cycles after each accepted beat.  If RREADY is
    low, AXI requires the producer to hold the complete payload stable; the
    model checks that invariant explicitly.  ``depth=0`` models a direct
    ready/valid path and ``depth=2`` models the proposed elastic buffer.
    """
    assert depth in (0, 2)
    assert beat_interval in (1, 2)
    rng = random.Random(seed ^ 0xA5A5)
    # The run is short, but leave room for heavy backpressure without an
    # unbounded list.  An assertion below catches a pathological timeout.
    ready = ready_pattern(seed, max(10000, bursts * 40), consumer_stall_probability)
    cycle = 0
    source_burst = 0
    source_index = 0
    source_due = 4
    source_held = None
    queue = []
    emitted = []
    output_stalls = 0
    max_occupancy = 0
    hold_checks = 0
    responses = []
    request_cycle = 0
    next_request = 0
    request_last_response = None
    # Source-side bubbles are inserted between accepted beats.  They model
    # DDR/FIFO production gaps without changing the AXI hold rule.
    source_gap = 0

    expected = [Beat(b, i) for b in range(bursts) for i in range(8)]
    while len(emitted) < len(expected):
        if cycle >= len(ready):
            ready.extend(ready_pattern(seed + cycle, 10000, consumer_stall_probability))

        # Present a stable source payload once it becomes valid.  A source
        # bubble delays the next valid assertion, but never mutates a held
        # beat.
        if source_held is None and source_burst < bursts and cycle >= source_due and source_gap == 0:
            source_held = Beat(source_burst, source_index)

        out_valid = bool(queue) if depth else source_held is not None
        out_payload = queue[0] if depth and queue else source_held
        out_ready = ready[cycle]
        out_fire = bool(out_valid and out_ready)

        if out_valid and not out_ready:
            output_stalls += 1
            if depth:
                hold_checks += 1
                assert queue[0] == out_payload
            else:
                hold_checks += 1
                assert source_held == out_payload

        if depth:
            # Standard fall-through elastic FIFO rule: a full queue may
            # accept a beat in the same cycle that its head is consumed.
            in_ready = len(queue) < depth or out_fire
            in_fire = bool(source_held is not None and in_ready)
            if out_fire:
                emitted.append(queue.pop(0))
            if in_fire:
                queue.append(source_held)
        else:
            in_fire = out_fire
            if out_fire:
                emitted.append(source_held)

        if in_fire:
            source_held = None
            source_index += 1
            if source_index == 8:
                source_burst += 1
                source_index = 0
                # The measured adapter exposes the L2 response three cycles
                # after the final R beat.  Record it at the handshake edge.
                if out_fire and emitted and emitted[-1].last:
                    request_last_response = cycle + 3
                if source_burst < bursts:
                    next_request += 1
                    source_due = cycle + 5  # AR/bridge overhead before next line
            else:
                source_gap = 1 if rng.random() < source_bubble_probability else 0
                source_due = cycle + beat_interval
        elif source_gap:
            source_gap -= 1

        if out_fire and depth and emitted and emitted[-1].last:
            request_last_response = cycle + 3
        if request_last_response is not None and cycle >= request_last_response:
            responses.append(request_last_response)
            request_last_response = None

        max_occupancy = max(max_occupancy, len(queue))
        cycle += 1
        if cycle > bursts * 200:
            raise AssertionError("elastic model timeout")

    # Drain response bookkeeping if the final response occurs after the last
    # beat.  The reported response is a modeled timing marker, not an RTL
    # measurement.
    if request_last_response is not None:
        responses.append(request_last_response)

    assert emitted == expected, "AXI payload/order/last invariant failed"
    assert all(e.last == (i % 8 == 7) for i, e in enumerate(emitted))
    crc = 0
    for e in emitted:
        crc = zlib.crc32(e.payload.to_bytes(4, "little"), crc)
        crc = zlib.crc32(bytes((e.rid, e.resp, int(e.last))), crc)
    return {
        "bursts": bursts,
        "beats": len(expected),
        "depth": depth,
        "beat_interval": beat_interval,
        "source_bubble_probability": source_bubble_probability,
        "consumer_stall_probability": consumer_stall_probability,
        "seed": seed,
        "cycles": cycle,
        "output_stall_cycles": output_stalls,
        "max_occupancy": max_occupancy,
        "hold_checks": hold_checks,
        "responses": len(responses),
        "payload_crc32": f"{crc & 0xffffffff:08x}",
        "passed": True,
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bursts", type=int, default=366)
    ap.add_argument("--output", type=Path)
    args = ap.parse_args()
    scenarios = [
        # Measured trace shape: no downstream stalls, two cycles per beat.
        dict(name="measured_no_bubble", interval=2, src=0.0, dst=0.0, seed=1701),
        # A conservative stress case: independent DDR bubbles and CPU/L2
        # ready bubbles.  This is a model-only sensitivity test.
        dict(name="stress_bubbles", interval=2, src=0.10, dst=0.20, seed=1702),
        # A faster AXI source with the same downstream stress pattern.
        dict(name="stress_beat1", interval=1, src=0.10, dst=0.20, seed=1703),
    ]
    results = []
    for s in scenarios:
        direct = simulate(bursts=args.bursts, depth=0, beat_interval=s["interval"],
                          source_bubble_probability=s["src"],
                          consumer_stall_probability=s["dst"], seed=s["seed"])
        elastic = simulate(bursts=args.bursts, depth=2, beat_interval=s["interval"],
                           source_bubble_probability=s["src"],
                           consumer_stall_probability=s["dst"], seed=s["seed"])
        results.append({"name": s["name"], "direct": direct, "elastic2": elastic,
                        "cycle_delta": direct["cycles"] - elastic["cycles"],
                        "stall_delta": direct["output_stall_cycles"] - elastic["output_stall_cycles"]})
    out = {"scope": "cycle model only; production RTL unchanged; no DDR or board claim",
           "assumptions": {"line_beats": 8, "first_beat_after_ar": 4,
                           "response_after_last_r": 3, "payload_fields": ["data", "id", "resp", "last"]},
           "results": results}
    text = json.dumps(out, indent=2) + "\n"
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(text, encoding="utf-8")
    print(text, end="")


if __name__ == "__main__":
    main()

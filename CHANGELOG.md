# Changelog

## 0.3.13 — 2026-11-30

- Reuse member slots to validate outage selections without a temporary map.

## 0.3.12 — 2026-11-30

- Validate active policies with a bit mask instead of a per-stage map.

## 0.3.11 — 2026-11-30

- Use a direct table for bounded migration pair lookups.

## 0.3.10 — 2026-11-29

- Reuse filtered migration witnesses across stages.

## 0.3.9 — 2026-11-29

- Prove strict-majority self-intersection without rebuilding a pair.

## 0.3.8 — 2026-11-29

- Reuse capacities for repeated migration outages.

## 0.3.7 — 2026-11-29

- Cache validated quorum bounds for repeated intersection checks.

## 0.3.6 — 2026-11-28

- Reuse validated membership and total weights for outage capacity queries.

## 0.3.5 — 2026-11-28

- Protect the validated voter snapshot from changes through the public members array.

## 0.3.4 — 2026-11-28

- Check disjoint witnesses in one pass over the voter array.

## 0.3.3 — 2026-11-27

- Skip quorum states that cannot reach the threshold with the remaining voters.

## 0.3.2 — 2026-11-27

- Prove intersection from a combined weight bound before allocating solver states when possible.

- Compress quorum states using the greatest common divisor of left weights.

## 0.3.1 — 2026-11-26

- Skip provably unreachable quorum states and zero-left-weight voters while
  preserving the reported work charge and witness selection.

## 0.3.0 — published, 2026-11-25

- Analyze simultaneous failure domains and produce exact minimum outage witnesses
  with the earliest failing migration stage.
- Reject fractional or inconsistent JSON number spellings that float conversion
  previously hid. Preserve exact integral exponent and decimal forms.
- Reproduce core scenarios with one command and verify them against independent
  subset enumeration and exact integer arithmetic.

## 0.2.0 — published, 2026-11-18

- Check each declared coexistence stage, including self-intersection.
- Identify the first failed stage with policy-specific disjoint witnesses or
  named outage capacity shortfalls.
- Share pair evaluations and a work budget across each report.
- Add typed API, JSON and CLI modes, three executable cases and an independent
  subset oracle. Retain the original two-policy interface.
- Rebuild and hash the verified CLI in both build modes. Match the pinned
  toolchain and verify the checked-out CI commit before recording success.

## 0.1.0 — published, 2026-11-16

- Exact intersection analysis for two bounded global weighted quorum policies.
- Deterministic disjoint witnesses and independent verifier.
- Outage capacity reports, bounded JSON/batch CLI, examples and exhaustive oracle.
- Published after actual-package extraction, Windows/Ubuntu CI and fresh registry installation checks.

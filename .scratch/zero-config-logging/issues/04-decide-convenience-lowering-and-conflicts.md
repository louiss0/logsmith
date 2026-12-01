# Decide convenience lowering and conflict rules

Type: grilling
Status: resolved
Blocked by: 02, 03

## Question

Decide how the Logger-level format convenience lowers into the existing Handler pipeline: whether it is exactly one implicit default handler, what happens when format convenience and explicit handlers are supplied together, whether advanced users can mix them, whether Handler also gains named constructors for built-in formats, and how the custom `String Function(Record)` seam remains visible without being mandatory.

## Answer

Ruled out of scope 2026-12-01: the effort was redrawn from v1.1 zero-config constructor ergonomics into a v2 use-case-oriented logger redesign. This is a scope closure, not a design resolution. Superseded by [use-case-loggers — Wayfinder Map](../../use-case-loggers/map.md).

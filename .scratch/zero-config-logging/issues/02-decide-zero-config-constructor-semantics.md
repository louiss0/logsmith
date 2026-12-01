# Decide zero-config constructor semantics

Type: grilling
Status: resolved
Blocked by: 01

## Question

Decide the exact constructor semantics for zero-config logging: what omitted handlers mean, what explicit empty handler lists mean after the behavior correction, how `Logger.silent` is shaped across the three logger kinds, whether `defaultLogger` becomes an ordinary zero-config logger, and what migration note v1.1 must state.

## Answer

Ruled out of scope 2026-12-01: the effort was redrawn from v1.1 zero-config constructor ergonomics into a v2 use-case-oriented logger redesign. This is a scope closure, not a design resolution. Superseded by [use-case-loggers — Wayfinder Map](../../use-case-loggers/map.md).

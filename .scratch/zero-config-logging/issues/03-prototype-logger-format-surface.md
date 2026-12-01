# Prototype Logger-level format selection

Type: prototype
Status: resolved
Blocked by: none

## Question

Prototype declarative built-in format selection directly on `Logger` so users do not need `Emitter` for the common path. Compare at least an enum-like format choice, typed format objects with options, and per-format named configuration helpers. Show what the simplest text, JSON, and logfmt call sites look like; identify where custom formatters and per-format options drop down to `Handler`.

## Answer

Ruled out of scope 2026-12-01: the effort was redrawn from v1.1 zero-config constructor ergonomics into a v2 use-case-oriented logger redesign. This is a scope closure, not a design resolution. Superseded by [use-case-loggers — Wayfinder Map](../../use-case-loggers/map.md).

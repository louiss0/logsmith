# Prototype Logger-level format selection

Type: prototype
Status: open
Blocked by: none

## Question

Prototype declarative built-in format selection directly on `Logger` so users do not need `Emitter` for the common path. Compare at least an enum-like format choice, typed format objects with options, and per-format named configuration helpers. Show what the simplest text, JSON, and logfmt call sites look like; identify where custom formatters and per-format options drop down to `Handler`.

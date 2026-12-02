# 11: Implement SilentLogger, CallbackLogger, and CompositeLogger

**What to build:** Silent, callback, and composite loggers provide the complete small-adapter layer: validating null-object behavior, custom Record output with contained failures, and ordered fan-out with lifecycle forwarding.

**Blocked by:** 01

**Status:** claimed
**Labels:** ready-for-agent

- [ ] SilentLogger accepts and validates events without output or I/O and has no extra configuration surface.
- [ ] CallbackLogger delivers immutable Records, preserves callback behavior through withAttrs, and contains callback exceptions.
- [ ] CompositeLogger rejects empty child lists and permits nested composites.
- [ ] Composite fan-out is ordered and attempts every child even when another child fails.
- [ ] Composite withAttrs derives every child and preserves structure without overriding child names.
- [ ] Composite flush and close attempt every child exposing equivalent lifecycle behavior.
- [ ] Error reporting follows the specified callback and fallback-diagnostic behavior.

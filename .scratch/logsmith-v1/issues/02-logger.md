# Implement Logger + call-site API + global surface

Type: task
Status: claimed
Blocked by: 01

Implement spec §2 (`docs/spec-v1.md`):

- One `Logger` class; named constructors `Logger.singleLine`, `Logger.multiline`, `Logger.boxed` — params: `name`, `handlers`, `captureCaller` (default false).
- Level methods `trace debug info success warning error fatal` + generic `log(level, msg, {attrs, error, stackTrace})`; unified signature `info(msg, {attrs, error, stackTrace})`.
- `withAttrs(Map<String, Object?>)` returns a Logger carrying persistent attrs (merged into each Record).
- Opt-in caller capture (lazy frame walk → `caller` string) when `captureCaller: true`.
- Opt-in zone reading: option mapping chosen `Zone.current` keys into record attrs.
- Top-level functions `info/warning/...` delegating to swappable `defaultLogger`.

Depends on ticket 01's Record/Level/Attr. Handler seam may not exist yet — accept a minimal `void Function(Record)`-shaped dispatch or coordinate with ticket 03's `Handler` if landed; keep the seam `String Function(Record)`-compatible. TDD.

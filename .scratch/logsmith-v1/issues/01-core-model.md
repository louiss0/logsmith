# Implement the core model: Level, Attr, Record, LoggerKind

Type: task
Status: open
Blocked by: none

Implement spec §1 (`docs/spec-v1.md`):

- `Level`: int wrapper, `abstract final class`, const `Level._`, statics trace(-8)/debug(-4)/info(0)/success(0, distinct identity)/warning(4)/error(8)/fatal(12), `const factory Level.custom(int value, String name)`. Comparators by int.
- `Attr<T>`: typed key-value over the closed serializable set (String, num, bool, DateTime, Duration, Uri, Iterables/Maps thereof) + `Attr.any(obj, toJson:)` escape hatch. Normalization into `Map<String, Object?>` closed-set values.
- `Record`: immutable; `time`, `level`, `message`, `attrs`, `name`, `error`, `stackTrace`, `kind`, `caller` (nullable, opt-in), `zone` (captured `Zone.current`).
- `LoggerKind` enum: singleLine, multiline, boxed.

TDD. Verify: `dart test`, `dart analyze`.

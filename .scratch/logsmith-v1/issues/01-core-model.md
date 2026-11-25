# Implement the core model: Level, Attr, Record, LoggerKind

Type: task
Status: resolved
Blocked by: none

Implement spec §1 (`docs/spec-v1.md`):

- `Level`: int wrapper, `abstract final class`, const `Level._`, statics trace(-8)/debug(-4)/info(0)/success(0, distinct identity)/warning(4)/error(8)/fatal(12), `const factory Level.custom(int value, String name)`. Comparators by int.
- `Attr<T>`: typed key-value over the closed serializable set (String, num, bool, DateTime, Duration, Uri, Iterables/Maps thereof) + `Attr.any(obj, toJson:)` escape hatch. Normalization into `Map<String, Object?>` closed-set values.
- `Record`: immutable; `time`, `level`, `message`, `attrs`, `name`, `error`, `stackTrace`, `kind`, `caller` (nullable, opt-in), `zone` (captured `Zone.current`).
- `LoggerKind` enum: singleLine, multiline, boxed.

TDD. Verify: `dart test`, `dart analyze`.

## Answer

Implemented `Level` (int wrapper, statics + `Level.custom`; `final class` since spec's `abstract final` + const factory can't compile), `Attr<T>` + `Attr.any` + closed-set normalization, immutable `Record` (incl. `caller`, `zone`), `LoggerKind` enum. Deviations recorded in subagent report and code comments.

Verification: `dart analyze` clean; `dart test` 15/15 pass.
Commit: `213a68f` (merged via merge commit into `integration/logsmith-v1`).

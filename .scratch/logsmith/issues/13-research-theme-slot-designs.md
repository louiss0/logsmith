# Research theme slot designs in other ecosystems

Type: research
Status: resolved
Blocked by: none

## Question

What styleable slots do other ecosystems' logging/output theming systems define, beyond logsmith's current list (per-level badge with text+padding, timestamp, logger name, message, attr key, attr value, separators/punctuation, `  │ ` continuation marker, error/stackTrace)? Survey at minimum: Rust terminal styling/logging (owo-colors, yansi, termcolor, tracing-subscriber, pretty_env_logger, fern — plus Cargo/rustc diagnostic rendering, a gold standard), Python `rich` (theme/styles) and structlog, JS chalk + pino-pretty, and Go lipgloss/charm. Report each system's slot list and flag anything logsmith's list is missing — e.g. dimmed vs emphasized secondary text, caller/file locations, separators, badges/icons, diff/stack-frame styling.

## Answer

Surveyed slot vocabularies range from fern's 5 level-colors to rich's ~170 named styles; the closest analogs to logsmith's design are structlog's `ColumnStyles` (reset, bright, 7 `level_*`, timestamp, logger_name, kv_key, kv_value) and charmbracelet/log's `Styles` struct (Timestamp, Caller, Prefix, Message, Key, Value, Separator, per-level map, per-key override maps). Beyond our current list, the recurring slots worth adopting are: caller/file:line (faint everywhere it's used), a muted-vs-emphasized secondary-text axis, connector labels (`at`/`in`/`with`), bracket/wrapper styles, scope/span names, per-key attr overrides, typed attr values (rich's `repr.*`/`json.*`), error sub-slots (rich's `traceback.*`: exc_type/exc_value/offset/note/border), diff addition/removal (rustc/cargo/glamour), level glyph/icon, thread/pid, url/hyperlink, and an explicit none/reset slot. Full per-system inventory, a 30-row consolidated candidate table, and design implications are in `.scratch/logsmith/research/theme-slot-designs.md`.

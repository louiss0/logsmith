/// Reserved top-level attr namespace owned by logsmith system structure.
///
/// Timers, visual scopes, repeat summaries, and environment capture all place
/// their payloads beneath this key so grouping wrappers keep system structure
/// top-level.
const String logsmithAttrKey = 'logsmith';

/// Reserved key under `logsmith` for environment capture source facts.
const String logsmithCaptureAttrKey = 'capture';

/// Reserved key under `logsmith` for repeat-coalescing summaries.
const String logsmithRepeatAttrKey = 'repeat';

/// Reserved key under `logsmith` for visual scope facts.
const String logsmithScopeAttrKey = 'scope';

/// Reserved key under `logsmith` for timer lifecycle facts.
const String logsmithTimerAttrKey = 'timer';

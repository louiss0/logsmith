/// logsmith portable core — platform-independent structured logging.
///
/// Import this library when application code needs the portable event model
/// and composition capabilities without native destinations:
///
/// - [Logger], [Record], [Level], and [IsolateIdentity] form the portable
///   event model. [IsolateIdentity] is portable immutable data; capturing the
///   current isolate is a native capability and throws [UnsupportedError] on
///   platforms without isolate support.
/// - [CompositeLogger], [AsyncLogger], [CallbackLogger], and [SilentLogger]
///   cover fan-out, bounded asynchronous delivery, custom output, and disabled
///   logging.
/// - [RuntimeController], [ControlledLogger], [RepeatCoalescingPolicy], and
///   [RuntimeControlCounters] provide explicit runtime control: numeric
///   minimum-level filtering, disabled delivery, pause with bounded replay,
///   repeat coalescing configuration, counters, and optional hooks.
/// - [SinkLogger] writes complete serialized frames to caller-supplied primary
///   and error text sinks with severity-aware routing.
/// - [PrintCapture] converts Dart `print` output inside a scoped dynamic
///   region into ordinary records without global monkey-patching or browser
///   console interception claims.
/// - [RecordSerializer] is the abstract serialization seam used by portable
///   sink output. Concrete serializers remain documented through
///   `package:logsmith/serialization.dart`.
/// - [TimeSource], [ScheduledCallback], [SystemTimeSource], and
///   [ManualTimeSource] provide the monotonic clock and single-shot cancellable
///   scheduling capability shared by timers and runtime repeat coalescing.
///   Time sources do not own wall-clock `Record.time`.
/// - [TimerLogger], [TimerHandle], [MeasurementContext], and
///   [TimerOperations] add named timer and scoped operation measurement around
///   any logger. Scoped operations support lexical synchronous/asynchronous
///   forms, manual handles, and nested child operations identified by
///   `parent_id`, ordered `path`, and one-based `depth`. Timer capability is
///   not part of the base [Logger] interface; timer operations throw a
///   documented [StateError] on pipelines with no timer capability.
/// - [GroupedLogger], [LoggerGrouping], and [groupAttrs] add structural attr
///   grouping: nested-map construction with namespace-context derivation and
///   one-shot helpers, without hidden group metadata or lifecycle semantics.
/// - [ScopeLogger] and [VisualScopeOperations] add visual operational scopes:
///   explicit scope objects with manual and lexical lifetimes, nested
///   `parent_id`/`path`/`depth` identity under `logsmith.scope`, semantic
///   outcomes and typed durations, and timer capability delegation. There is
///   no hidden zone or global propagation, no timeout, and no automatic
///   finalization or cancellation.
///
/// Native-oriented destinations such as `TerminalLogger`, `MachineLogger`,
/// and `FileLogger`, terminal themes and capability types, and native
/// environment capture are available from the superset import
/// `package:logsmith/logsmith.dart`.
library;

export 'src/isolate_identity.dart';
export 'src/level.dart';
export 'src/v2/adapters.dart'
    show
        AsyncErrorHandler,
        AsyncLogger,
        CallbackErrorHandler,
        CallbackLogger,
        CompositeLogger,
        SilentLogger;
export 'src/v2/capture_support.dart' show CaptureErrorHandler;
export 'src/v2/grouping.dart' show GroupedLogger, LoggerGrouping, groupAttrs;
export 'src/v2/logger.dart';
export 'src/v2/print_capture.dart';
export 'src/v2/record.dart';
export 'src/v2/record_serializer.dart';
export 'src/v2/runtime_control.dart';
export 'src/v2/scopes.dart';
export 'src/v2/sink_logger.dart';
export 'src/v2/time_source.dart';
export 'src/v2/timers.dart'
    show MeasurementContext, TimerHandle, TimerLogger, TimerOperations;

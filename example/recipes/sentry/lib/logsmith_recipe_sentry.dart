/// Compile-checked Sentry integration recipe for logsmith.
///
/// This is an example-private copyable recipe package, not a published
/// integration package or core logsmith API. The factory returns a logsmith
/// `CallbackLogger` that forwards immutable records into Sentry breadcrumbs,
/// structured logs, and hybrid issue events while the application owns all
/// Sentry lifecycle decisions.
library;

export 'sentry_recipe.dart';

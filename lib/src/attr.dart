/// A typed key-value attribute attached to a [Record].
///
/// `T` ranges over the closed serializable set: `String`, `num`, `bool`,
/// `DateTime`, `Duration`, `Uri`, and `Iterable`/`Map` thereof.
/// Use [Attr.any] for arbitrary objects.
class Attr<T> {
  const Attr(this.key, this.value);

  /// Escape hatch for arbitrary objects; [toJson] must produce a value in
  /// the closed serializable set.
  Attr.any(
    this.key,
    Object? object, {
    required Object? Function(Object? object) toJson,
  }) : value = toJson(object) as T;

  final String key;
  final T value;
}

/// Normalizes [value] into the closed serializable set.
///
/// `String`, `num`, `bool`, `DateTime`, `Duration`, `Uri`, and `null`
/// pass through unchanged. `Iterable` and `Map` values are normalized
/// recursively; map keys are stringified. An [Attr] contributes its
/// normalized [Attr.value]. Anything else throws [ArgumentError].
Object? normalizeAttrValue(Object? value) {
  switch (value) {
    case null ||
        String() ||
        num() ||
        bool() ||
        DateTime() ||
        Duration() ||
        Uri():
      return value;
    case Attr(:final value):
      return normalizeAttrValue(value);
    case Map():
      return Map<String, Object?>.unmodifiable({
        for (final MapEntry(:key, :value) in value.entries)
          '$key': normalizeAttrValue(value),
      });
    case Iterable():
      return List<Object?>.unmodifiable([
        for (final e in value) normalizeAttrValue(e),
      ]);
    default:
      throw ArgumentError.value(
        value,
        'value',
        'not in the closed serializable set; use Attr.any with toJson',
      );
  }
}

/// Normalizes an attribute map into `Map<String, Object?>`.
Map<String, Object?> normalizeAttrs(Map<String, Object?> attrs) => {
  for (final MapEntry(:key, :value) in attrs.entries)
    key: normalizeAttrValue(value),
};

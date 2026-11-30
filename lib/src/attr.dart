/// Normalizes [value] into the closed serializable set.
///
/// `String`, `num`, `bool`, `DateTime`, `Duration`, `Uri`, and `null`
/// pass through unchanged. `Iterable` and `Map` values are normalized
/// recursively; map keys are stringified. Anything else throws
/// [ArgumentError]. Serialize custom objects before adding them as attrs.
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
        'not in the closed serializable set; serialize custom objects first',
      );
  }
}

/// Normalizes an attribute map into `Map<String, Object?>`.
Map<String, Object?> normalizeAttrs(Map<String, Object?> attrs) => {
  for (final MapEntry(:key, :value) in attrs.entries)
    key: normalizeAttrValue(value),
};

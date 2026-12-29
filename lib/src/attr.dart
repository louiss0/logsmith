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

/// Merges [overrides] over [base] using universal deep attr merge rules.
///
/// This is the single attr-merge implementation shared by every attrs layer.
/// Both inputs are validated and recursively normalized, and the returned map
/// is an immutable snapshot that shares no mutable nested state with either
/// input. Collisions use later-over-earlier precedence:
///
/// - when both sides of a collision are maps, they merge recursively;
/// - scalar values and explicit nulls replace earlier values;
/// - when only one side is a map, the later value replaces the earlier value.
///
/// Explicit null remains distinct from absence: an absent override keeps the
/// earlier value, while an explicit null replaces it.
Map<String, Object?> mergeAttrs(
  Map<String, Object?> base,
  Map<String, Object?> overrides,
) {
  final merged = <String, Object?>{
    for (final MapEntry(:key, :value) in base.entries)
      key: normalizeAttrValue(value),
  };
  for (final MapEntry(:key, :value) in overrides.entries) {
    final later = normalizeAttrValue(value);
    merged[key] = merged.containsKey(key)
        ? _mergeNormalizedValues(merged[key], later)
        : later;
  }
  return Map<String, Object?>.unmodifiable(merged);
}

Object? _mergeNormalizedValues(Object? earlier, Object? later) {
  if (earlier is Map<String, Object?> && later is Map<String, Object?>) {
    return _mergeNormalizedMaps(earlier, later);
  }
  return later;
}

Map<String, Object?> _mergeNormalizedMaps(
  Map<String, Object?> base,
  Map<String, Object?> overrides,
) {
  final merged = <String, Object?>{...base};
  for (final MapEntry(:key, :value) in overrides.entries) {
    merged[key] = merged.containsKey(key)
        ? _mergeNormalizedValues(merged[key], value)
        : value;
  }
  return Map<String, Object?>.unmodifiable(merged);
}

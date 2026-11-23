// Tolerant JSON readers shared by the datamodels. None of them throw.

int readInt(Object? v, {required int fallback, int? min, int? max}) {
  int result;
  if (v is int) {
    result = v;
  } else if (v is double && v.isFinite && v == v.truncateToDouble()) {
    result = v.toInt();
  } else {
    result = fallback;
  }
  if (min != null && result < min) result = min;
  if (max != null && result > max) result = max;
  return result;
}

/// NaN and infinity (as a value or after parsing) give [fallback].
double readDouble(
  Object? v, {
  required double fallback,
  double? min,
  double? max,
}) {
  double result = (v is num && v.toDouble().isFinite) ? v.toDouble() : fallback;
  if (min != null && result < min) result = min;
  if (max != null && result > max) result = max;
  return result;
}

bool readBool(Object? v, {required bool fallback}) => v is bool ? v : fallback;

String readString(Object? v, {required String fallback, int? maxLength}) {
  final s = v is String ? v : fallback;
  if (maxLength != null && s.length > maxLength) {
    return s.substring(0, maxLength);
  }
  return s;
}

/// Matches [v] against `Enum.name`. Unknown or non-string values give [fallback].
T readEnum<T extends Enum>(Object? v, List<T> values, T fallback) {
  if (v is String) {
    for (final e in values) {
      if (e.name == v) return e;
    }
  }
  return fallback;
}

/// Strict enum lookup used by `tryParse`: null when [v] is not a known name.
T? readEnumOrNull<T extends Enum>(Object? v, List<T> values) {
  if (v is String) {
    for (final e in values) {
      if (e.name == v) return e;
    }
  }
  return null;
}

/// Maps each element with [item]; elements that map to null are dropped.
/// A non-list value gives an empty list.
List<T> readList<T>(Object? v, T? Function(Object?) item) {
  if (v is! List) return <T>[];
  final out = <T>[];
  for (final e in v) {
    T? parsed;
    try {
      parsed = item(e);
    } catch (_) {
      parsed = null;
    }
    if (parsed != null) out.add(parsed);
  }
  return out;
}

/// Accepts a [DateTime], an int (epoch millis), an ISO-8601 string, or any
/// object with a `toDate()` method (such as a Firestore `Timestamp`).
DateTime readTime(Object? v, {required DateTime fallback}) {
  if (v is DateTime) return v;
  if (v is int) {
    try {
      return DateTime.fromMillisecondsSinceEpoch(v, isUtc: true);
    } catch (_) {
      return fallback;
    }
  }
  if (v is String) return DateTime.tryParse(v) ?? fallback;
  if (v != null) {
    try {
      final d = (v as dynamic).toDate();
      if (d is DateTime) return d;
    } catch (_) {
      // fall through
    }
  }
  return fallback;
}

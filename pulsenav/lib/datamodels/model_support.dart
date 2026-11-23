// Shared helpers for the datamodels: deep value equality, UTC time parsing,
// word normalization and a sentinel for nullable `copyWith` parameters.
// Depends only on dart:core and json_helpers.
import 'json_helpers.dart';

/// Default for timestamps that are missing or unparseable.
final DateTime kEpochUtc = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

/// Sentinel that lets `copyWith` tell "not passed" apart from an explicit null.
class Unset {
  const Unset();
}

const Unset kUnset = Unset();

/// Reads a timestamp (DateTime, millis, ISO string or Firestore Timestamp) as UTC.
DateTime readUtcTime(Object? v, {DateTime? fallback}) =>
    readTime(v, fallback: fallback ?? kEpochUtc).toUtc();

/// Optional timestamp: null when [v] is null or unparseable.
DateTime? readUtcTimeOrNull(Object? v) {
  if (v == null) return null;
  final t = readTime(v, fallback: kEpochUtc);
  // readTime returns the fallback instance when it could not parse.
  if (identical(t, kEpochUtc)) return null;
  return t.toUtc();
}

String isoUtc(DateTime t) => t.toUtc().toIso8601String();

/// Rounds finite numbers, clamps to [min]..[max]; anything else gives [fallback].
int readClampedInt(Object? v,
    {required int fallback, required int min, required int max}) {
  if (v is num && v.toDouble().isFinite) {
    final r = v.round();
    return r < min ? min : (r > max ? max : r);
  }
  return fallback;
}

/// Trims, collapses whitespace and keeps at most [maxWords] words.
String limitWords(String s, int maxWords) {
  final words = s.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  return words.take(maxWords).join(' ');
}

/// Upper-cases and cuts to 1..3 words. Returns [fallback] when nothing is left.
String normalizeDistilled(Object? v, {required String fallback}) {
  if (v is! String) return fallback;
  final out = limitWords(v.toUpperCase(), 3);
  return out.isEmpty ? fallback : out;
}

bool deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !deepEquals(a[k], b[k])) return false;
    }
    return true;
  }
  return a == b;
}

int deepHash(Object? v) {
  if (v is List) return Object.hashAll(v.map(deepHash));
  if (v is Map) {
    return Object.hashAllUnordered(
      v.entries.map((e) => Object.hash(e.key, deepHash(e.value))),
    );
  }
  return v.hashCode;
}

List<String> readStringList(Object? v, {int? maxItems}) {
  final list = readList<String>(v, (e) => e is String ? e : null);
  return List.unmodifiable(
      maxItems != null && list.length > maxItems ? list.sublist(0, maxItems) : list);
}

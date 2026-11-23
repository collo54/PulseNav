import 'tactile_read_result.dart';

/// One persisted reading session. It carries exactly the fields of
/// [TactileReadResult] (requirement 3.11) and is a separate class so the
/// session log schema can evolve. The JSON is the flat result JSON.
class ScanSessionRecord {
  final TactileReadResult result;

  const ScanSessionRecord(this.result);

  String get id => result.id;

  factory ScanSessionRecord.fromJson(Map<String, dynamic> json) =>
      ScanSessionRecord(TactileReadResult.fromJson(json));

  Map<String, dynamic> toJson() => result.toJson();

  ScanSessionRecord copyWith({TactileReadResult? result}) =>
      ScanSessionRecord(result ?? this.result);

  @override
  bool operator ==(Object other) =>
      other is ScanSessionRecord && other.result == result;

  @override
  int get hashCode => result.hashCode;

  @override
  String toString() => 'ScanSessionRecord(${toJson()})';
}

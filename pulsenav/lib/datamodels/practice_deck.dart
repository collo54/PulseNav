// ignore_for_file: use_null_aware_elements
import 'json_helpers.dart';
import 'model_support.dart';

enum DeckSourceType { builtIn, caregiverCurated, aiAdaptive, touchRecorded }

class PracticeDeck {
  static const int titleMaxLength = 100;
  static const int descriptionMaxLength = 500;
  static const int minPrompts = 1, maxPrompts = 50;
  static const int maxPromptWords = 3;
  static const int idMaxLength = 128;

  /// Used when a stored deck has no valid prompts (a deck needs at least one).
  static const String defaultPrompt = 'EAT';

  final String id;
  final String title; // max 100
  final String description; // max 500
  final List<String> prompts; // 1..50, each 1..3 words
  final List<String> targetLetters;
  final DeckSourceType sourceType;
  final String? shareCode;
  final DateTime updatedAt; // UTC

  const PracticeDeck({
    required this.id,
    this.title = '',
    this.description = '',
    this.prompts = const [defaultPrompt],
    this.targetLetters = const [],
    this.sourceType = DeckSourceType.builtIn,
    this.shareCode,
    required this.updatedAt,
  });

  /// Keeps prompts that have 1 to 3 words (longer ones are cut to 3 words),
  /// drops empty ones, keeps at most 50, and falls back to [defaultPrompt].
  static List<String> normalizePrompts(Object? raw) {
    final out = <String>[];
    if (raw is List) {
      for (final p in raw) {
        if (p is! String) continue;
        final s = limitWords(p, maxPromptWords);
        if (s.isNotEmpty) out.add(s);
        if (out.length == maxPrompts) break;
      }
    }
    return List.unmodifiable(out.isEmpty ? const [defaultPrompt] : out);
  }

  factory PracticeDeck.fromJson(Map<String, dynamic> json) {
    final share = json['shareCode'];
    return PracticeDeck(
      id: readString(json['id'], fallback: '', maxLength: idMaxLength),
      title: readString(json['title'], fallback: '', maxLength: titleMaxLength),
      description: readString(json['description'],
          fallback: '', maxLength: descriptionMaxLength),
      prompts: normalizePrompts(json['prompts']),
      targetLetters: readStringList(json['targetLetters']),
      sourceType: readEnum(
          json['sourceType'], DeckSourceType.values, DeckSourceType.builtIn),
      shareCode: share is String && share.isNotEmpty ? share : null,
      updatedAt: readUtcTime(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'description': description,
        'prompts': prompts,
        'targetLetters': targetLetters,
        'sourceType': sourceType.name,
        'shareCode': shareCode,
        'updatedAt': isoUtc(updatedAt),
      };

  /// Pass an explicit `null` for [shareCode] to clear it. Length limits and
  /// prompt rules are re-applied to the copy.
  PracticeDeck copyWith({
    String? id,
    String? title,
    String? description,
    List<String>? prompts,
    List<String>? targetLetters,
    DeckSourceType? sourceType,
    Object? shareCode = kUnset,
    DateTime? updatedAt,
  }) =>
      PracticeDeck.fromJson({
        ...toJson(),
        if (id != null) 'id': id,
        if (title != null) 'title': title,
        if (description != null) 'description': description,
        if (prompts != null) 'prompts': prompts,
        if (targetLetters != null) 'targetLetters': targetLetters,
        if (sourceType != null) 'sourceType': sourceType.name,
        if (!identical(shareCode, kUnset)) 'shareCode': shareCode,
        if (updatedAt != null) 'updatedAt': isoUtc(updatedAt),
      });

  @override
  bool operator ==(Object other) =>
      other is PracticeDeck &&
      other.id == id &&
      other.title == title &&
      other.description == description &&
      deepEquals(other.prompts, prompts) &&
      deepEquals(other.targetLetters, targetLetters) &&
      other.sourceType == sourceType &&
      other.shareCode == shareCode &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
        id,
        title,
        description,
        deepHash(prompts),
        deepHash(targetLetters),
        sourceType,
        shareCode,
        updatedAt,
      );

  @override
  String toString() => 'PracticeDeck(${toJson()})';
}

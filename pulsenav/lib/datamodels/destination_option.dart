import '../core/summary_sanitizer.dart';

enum DestinationOptionKind { reply, messageSender, contact, share }

/// One way to send the Formatted_Message (requirement 9.7).
class DestinationOption {
  final DestinationOptionKind kind;
  final String label; // Destination_Label Morse text (requirement 9.12)
  final String name; // announcement name, e.g. "Reply to <sender>"

  const DestinationOption({
    required this.kind,
    required this.label,
    required this.name,
  });

  @override
  bool operator ==(Object other) =>
      other is DestinationOption &&
      other.kind == kind &&
      other.label == label &&
      other.name == name;

  @override
  int get hashCode => Object.hash(kind, label, name);

  @override
  String toString() => 'DestinationOption($kind, $label, $name)';
}

/// Pure builder of the Destination_Label (requirement 9.12).
abstract final class DestinationLabel {
  static const int maxSenderLength = 12;

  static String letterFor(DestinationOptionKind kind) => switch (kind) {
        DestinationOptionKind.reply => 'R',
        DestinationOptionKind.messageSender => 'M',
        DestinationOptionKind.contact => 'C',
        DestinationOptionKind.share => 'S',
      };

  /// The option letter. For reply and messageSender it is followed by the
  /// sender name reduced to supported characters and cut to 12 characters. The inter-letter gap between the two parts
  /// comes from Morse playback, so no separator is inserted.
  static String build(DestinationOptionKind kind, {String? senderName}) {
    final letter = letterFor(kind);
    if (kind != DestinationOptionKind.reply &&
        kind != DestinationOptionKind.messageSender) {
      return letter;
    }
    var name = SummarySanitizer.reduceToSupported(senderName ?? '');
    if (name.length > maxSenderLength) {
      name = name.substring(0, maxSenderLength);
    }
    return '$letter$name';
  }
}

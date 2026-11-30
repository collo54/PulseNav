/// One entry of a `listContactPage` result. It has no phone number field: the
/// number stays in Kotlin memory behind [token] (requirement 12.25).
class ContactEntry {
  final String token; // opaque, 1..64 characters
  final String displayName;
  final String label; // Contact_Label, supported characters or digits

  const ContactEntry({
    required this.token,
    required this.displayName,
    required this.label,
  });

  /// Strict: null unless all three fields are Strings and `token` has 1 to 64
  /// characters. Never throws.
  static ContactEntry? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      final token = raw['token'];
      final displayName = raw['displayName'];
      final label = raw['label'];
      if (token is! String || token.isEmpty || token.length > 64) return null;
      if (displayName is! String) return null;
      if (label is! String) return null;
      return ContactEntry(token: token, displayName: displayName, label: label);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'token': token,
        'displayName': displayName,
        'label': label,
      };

  @override
  bool operator ==(Object other) =>
      other is ContactEntry &&
      other.token == token &&
      other.displayName == displayName &&
      other.label == label;

  @override
  int get hashCode => Object.hash(token, displayName, label);

  @override
  String toString() => 'ContactEntry(${toJson()})';
}

/// Typed exceptions used across services. Raw `PlatformException`s never
/// leave the service layer.
abstract class PulseNavException implements Exception {
  const PulseNavException(this.message);
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// The native bridge channels could not be bound or the platform side is missing.
class NativeBridgeUnavailableException extends PulseNavException {
  const NativeBridgeUnavailableException([super.message = 'Native bridge unavailable']);
}

/// Kotlin rejected a command with `invalid_arguments`.
class InvalidArgumentsException extends PulseNavException {
  const InvalidArgumentsException([super.message = 'Invalid arguments']);
}

/// A caregiver share code did not match any deck.
class DeckNotFoundException extends PulseNavException {
  const DeckNotFoundException([super.message = 'Deck not found']);
}

/// A deck failed validation. `invalidPromptIndex` is the first bad prompt.
class DeckValidationException extends PulseNavException {
  const DeckValidationException([super.message = 'Invalid deck', this.invalidPromptIndex]);
  final int? invalidPromptIndex;
}

/// Adaptive deck generation had fewer than 2 unlocked letters.
class AdaptiveDeckException extends PulseNavException {
  const AdaptiveDeckException([super.message = 'Adaptive deck cannot be generated']);
}

/// Linking a guest account to a credential failed.
class LinkFailedException extends PulseNavException {
  const LinkFailedException([super.message = 'Account link failed']);
}

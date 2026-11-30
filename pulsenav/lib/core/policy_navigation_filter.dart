enum PolicyNavDecision { allow, deny }

/// Pure navigation filter for the in-app policy viewer.
abstract final class PolicyNavigationFilter {
  static const Set<String> allowedHosts = {
    'pulse-nav.web.app',
    'pulse-nav.firebaseapp.com',
  };

  /// Allows only `https` URLs whose host equals (never contains) an allowed
  /// host. Everything else, including unparsable URLs, is denied.
  static PolicyNavDecision decide(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return PolicyNavDecision.deny;
    if (uri.scheme != 'https') return PolicyNavDecision.deny;
    // Uri.host is lower-cased by the parser; the port is not part of it.
    if (allowedHosts.contains(uri.host)) return PolicyNavDecision.allow;
    return PolicyNavDecision.deny;
  }
}

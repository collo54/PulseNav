/// Single source of truth for Firestore document and collection paths.
/// Pure static functions; no Firebase imports.
abstract final class DocumentPaths {
  static String user(String uid) => 'users/$uid';
  static String tactilePrefs(String uid) => 'users/$uid/settings/tactile_prefs';
  static String learningProfile(String uid) => 'users/$uid/learning/morse_profile';
  static String scanSessions(String uid) => 'users/$uid/scan_sessions';
  static String scanSession(String uid, String id) => '${scanSessions(uid)}/$id';
  static String drillAttempts(String uid) => 'users/$uid/drill_attempts';
  static String drillAttempt(String uid, String id) => '${drillAttempts(uid)}/$id';
  static String practiceDecks(String uid) => 'users/$uid/practice_decks';
  static String practiceDeck(String uid, String id) => '${practiceDecks(uid)}/$id';
  static String weeklySummaries(String uid) => 'users/$uid/weekly_summaries';
  static String weeklySummary(String uid, String weekId) => '${weeklySummaries(uid)}/$weekId';
  static String sharedDecks() => 'shared_decks';
  static String sharedDeck(String code) => 'shared_decks/$code';
}

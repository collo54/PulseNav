/// External download link for the app.
abstract final class DownloadUrls {
  /// A GitHub release or Drive link the owner fills in before the first deploy
  /// of the Download page. Never a file hosted on the Project_Website.
  static const String externalDownload = '[[OWNER: external_download_url]]';
}

class AppShareInfo {
  static const String appName = 'Advent Study Hub';
  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=adventist.study.hub';
  static const String appIconAsset = 'assets/icon_launcher_safe.png';

  static String get appLinkLine => '📲 Download $appName: $playStoreUrl';

  static String withDownloadLink(String text) => '$text\n\n$appLinkLine';
}

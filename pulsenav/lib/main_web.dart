import 'package:flutter/widgets.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'website/website_app.dart';

/// Web_Entry_Point of the Project_Website. Build with
/// `flutter build web -t lib/main_web.dart --release`.
void main() {
  usePathUrlStrategy();
  runApp(const WebsiteApp());
}

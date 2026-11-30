import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/website/page_scaffold.dart';
import 'package:pulsenav/website/router.dart';

const websitePaths = <String>[
  WebsiteRoutes.home,
  WebsiteRoutes.features,
  WebsiteRoutes.howItWorks,
  WebsiteRoutes.privacySummary,
  WebsiteRoutes.download,
];

Future<void> pumpWebsitePage(
  WidgetTester tester,
  String path, {
  double width = 1280,
  double textScale = 1.0,
  AppThemeMode mode = AppThemeMode.light,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(mode),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: WebsiteRouter.pageFor(path),
    ),
  );
  await tester.pump();
}

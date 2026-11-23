import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/app_check_service.dart';

/// The App_Check_Service. Override in tests with a fake client.
final appCheckServiceProvider = Provider<AppCheckService>(
  (ref) => AppCheckService(),
);

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'native_bridge_service.dart';

/// Single shared [NativeBridgeService]. Tests override this provider.
final nativeBridgeServiceProvider =
    Provider<NativeBridgeService>((ref) => NativeBridgeService());

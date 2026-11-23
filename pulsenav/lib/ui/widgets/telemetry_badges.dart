import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../datamodels/route_event.dart';
import '../../datamodels/tactile_read_result.dart';
import '../../providers/ai_reader_provider.dart';
import '../../providers/routing_inspector_provider.dart';
import '../../providers/telemetry_provider.dart';
import '../app_colors.dart';
import '../app_spacing.dart';

/// One status pill: icon plus text, with a full-sentence [Semantics] label.
/// Color only tints the border, so state never depends on color.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.icon,
    required this.text,
    required this.semanticsLabel,
    this.accent,
  });

  final IconData icon;
  final String text;
  final String semanticsLabel;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    return Semantics(
      container: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: accent ?? palette.borderStrong, width: 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: palette.textPrimary),
            const SizedBox(width: AppSpacing.xxs),
            Flexible(
              child: Text(
                text,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The reader's status pills: connectivity, route (ON-DEVICE, CLOUD,
/// OFFLINE FALLBACK, DEEP VERIFY), on-device model state and reading mode.
/// Reads providers only.
class TelemetryBadges extends ConsumerWidget {
  const TelemetryBadges({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppColorPalette.of(context);
    final offline = ref.watch(offlineProvider).value ?? false;
    final reader = ref.watch(aiReaderProvider);
    final inspector = ref.watch(routingInspectorProvider);
    final model =
        ref.watch(onDeviceModelProvider).value ?? inspector.modelState;
    final lastRoute = inspector.lastEvent?.actualRoute;

    final pills = <Widget>[
      if (offline)
        StatusPill(
          icon: Icons.airplanemode_active,
          text: 'OFFLINE / AIRPLANE MODE',
          semanticsLabel: 'No network. Offline or airplane mode.',
          accent: palette.offlineBadge,
        ),
      _routePill(palette, reader, lastRoute),
      if (model != null) _modelPill(palette, model),
      reader.mode == ReadingMode.spell
          ? const StatusPill(
              icon: Icons.spellcheck,
              text: 'SPELL',
              semanticsLabel: 'Reading mode: Spell',
            )
          : const StatusPill(
              icon: Icons.auto_awesome,
              text: 'SMART GLANCE',
              semanticsLabel: 'Reading mode: Smart Glance',
            ),
    ];
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: pills,
    );
  }

  Widget _routePill(
      AppColorPalette palette, ReaderState reader, RouteKind? last) {
    if (reader.deepVerifyBusy) {
      return StatusPill(
        icon: Icons.manage_search,
        text: 'DEEP VERIFY (running)',
        semanticsLabel: 'Deep Verify request is running',
        accent: palette.cloudFallbackBadge,
      );
    }
    switch (last) {
      case RouteKind.deepVerifyCloud:
        return StatusPill(
          icon: Icons.manage_search,
          text: 'DEEP VERIFY',
          semanticsLabel: 'Last route: Deep Verify in the cloud',
          accent: palette.cloudFallbackBadge,
        );
      case RouteKind.inCloud:
        return StatusPill(
          icon: Icons.cloud,
          text: 'CLOUD FALLBACK',
          semanticsLabel: 'Last route: cloud fallback',
          accent: palette.cloudFallbackBadge,
        );
      case RouteKind.deterministicFallback:
        return StatusPill(
          icon: Icons.cloud_off,
          text: 'OFFLINE FALLBACK',
          semanticsLabel: 'Last route: offline fallback, no model was used',
          accent: palette.offlineBadge,
        );
      case RouteKind.onDevice:
      case null:
        return const StatusPill(
          icon: Icons.smartphone,
          text: 'ON-DEVICE',
          semanticsLabel: 'Route: on-device',
        );
    }
  }

  Widget _modelPill(AppColorPalette palette, OnDeviceModelEvent m) {
    final (icon, word) = switch (m.status) {
      OnDeviceStatus.AVAILABLE => (Icons.check_circle, 'READY'),
      OnDeviceStatus.DOWNLOADABLE => (Icons.download, 'DOWNLOADABLE'),
      OnDeviceStatus.DOWNLOADING => (Icons.downloading, 'DOWNLOADING'),
      OnDeviceStatus.UNAVAILABLE => (Icons.block, 'UNAVAILABLE'),
    };
    final extra = m.download == OnDeviceDownloadState.downloadFailed
        ? ' (download failed)'
        : '';
    return StatusPill(
      icon: icon,
      text: 'MODEL $word$extra',
      semanticsLabel: 'On-device model: ${word.toLowerCase()}$extra',
    );
  }
}

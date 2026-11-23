import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../datamodels/route_event.dart';
import '../../datamodels/tactile_read_result.dart';
import '../../providers/ai_reader_provider.dart';
import '../../providers/routing_inspector_provider.dart';
import '../../providers/telemetry_provider.dart';
import '../app_spacing.dart';
import '../chip_style.dart';
import 'status_chip.dart';

/// One status pill: icon plus text on a flat fill, with a full-sentence
/// [Semantics] label. The fill never carries the state alone.
class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.icon,
    required this.text,
    required this.semanticsLabel,
    this.fill = ChipFill.whiteOutlined,
  });

  final IconData icon;
  final String text;
  final String semanticsLabel;
  final ChipFill fill;

  @override
  Widget build(BuildContext context) => StatusChip(
        icon: icon,
        text: text,
        semanticsLabel: semanticsLabel,
        fill: fill,
      );
}

/// The reader's status pills: connectivity, route (ON-DEVICE, CLOUD,
/// OFFLINE FALLBACK, DEEP VERIFY), on-device model state and reading mode.
/// Reads providers only.
class TelemetryBadges extends ConsumerWidget {
  const TelemetryBadges({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(offlineProvider).value ?? false;
    final reader = ref.watch(aiReaderProvider);
    final inspector = ref.watch(routingInspectorProvider);
    final model =
        ref.watch(onDeviceModelProvider).value ?? inspector.modelState;
    final lastRoute = inspector.lastEvent?.actualRoute;

    final pills = <Widget>[
      if (offline)
        const StatusPill(
          icon: Icons.airplanemode_active,
          text: 'OFFLINE / AIRPLANE MODE',
          semanticsLabel: 'No network. Offline or airplane mode.',
          fill: ChipFill.amber,
        ),
      _routePill(reader, lastRoute, model),
      if (model != null) _modelPill(model),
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
      ReaderState reader, RouteKind? last, OnDeviceModelEvent? model) {
    if (reader.deepVerifyBusy) {
      return const StatusPill(
        icon: Icons.manage_search,
        text: 'DEEP VERIFY (running)',
        semanticsLabel: 'Deep Verify request is running',
        fill: ChipFill.periwinkle,
      );
    }
    switch (last) {
      case RouteKind.deepVerifyCloud:
        return const StatusPill(
          icon: Icons.manage_search,
          text: 'DEEP VERIFY',
          semanticsLabel: 'Last route: Deep Verify in the cloud',
          fill: ChipFill.periwinkle,
        );
      case RouteKind.inCloud:
        return const StatusPill(
          icon: Icons.cloud,
          text: 'CLOUD FALLBACK',
          semanticsLabel: 'Last route: cloud fallback',
        );
      case RouteKind.deterministicFallback:
        return const StatusPill(
          icon: Icons.cloud_off,
          text: 'OFFLINE FALLBACK',
          semanticsLabel: 'Last route: offline fallback, no model was used',
          fill: ChipFill.amber,
        );
      case RouteKind.onDevice:
        return const StatusPill(
          icon: Icons.smartphone,
          text: 'ON-DEVICE',
          semanticsLabel: 'Route: on-device',
          fill: ChipFill.mint,
        );
      case null:
        // No request yet: derive from the on-device model status.
        final status = model?.status;
        if (status == OnDeviceStatus.AVAILABLE) {
          return const StatusPill(
            icon: Icons.smartphone,
            text: 'ON-DEVICE',
            semanticsLabel: 'On-device, on-device model available',
            fill: ChipFill.mint,
          );
        }
        final word = switch (status) {
          null => 'status unknown',
          OnDeviceStatus.DOWNLOADABLE => 'downloadable',
          OnDeviceStatus.DOWNLOADING => 'downloading',
          _ => 'unavailable',
        };
        return StatusPill(
          icon: Icons.cloud,
          text: 'CLOUD',
          semanticsLabel: status == null
              ? 'Cloud, on-device model status unknown'
              : 'Cloud, on-device model $word',
        );
    }
  }

  Widget _modelPill(OnDeviceModelEvent m) {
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

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../datamodels/route_event.dart';
import '../../providers/inference_override_provider.dart';
import '../../providers/remote_config_provider.dart';
import '../../providers/routing_inspector_provider.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import '../chip_style.dart';
import '../../datamodels/tactile_read_result.dart';
import 'accessible_control.dart';
import 'editorial_card.dart';
import 'status_chip.dart';

/// Hybrid Routing Inspector (requirements 7.18 to 7.20).
///
/// Shows the on-device model status, configured Inference_Mode, cloud model
/// and, for the last request, the route, reason, latency, App Check provider
/// and AI backend, plus a history of up to 20 route events, newest first.
/// With [compact] it is an expandable panel, collapsed by default, that shows
/// a one-line summary while collapsed.
class HybridRoutingInspector extends ConsumerStatefulWidget {
  const HybridRoutingInspector({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<HybridRoutingInspector> createState() =>
      _HybridRoutingInspectorState();
}

class _HybridRoutingInspectorState
    extends ConsumerState<HybridRoutingInspector> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final inspector = ref.watch(routingInspectorProvider);
    final config = ref.watch(remoteConfigProvider);
    final override = ref.watch(inferenceModeOverrideProvider);
    final last = inspector.lastEvent;
    final showBody = !widget.compact || _expanded;

    final configuredMode = override?.name ?? config.aiInferenceMode;
    final modeText =
        override == null ? configuredMode : '$configuredMode (debug override)';
    final onDeviceStatus = inspector.modelState?.status ?? last?.onDeviceStatus;

    final summary = last == null
        ? 'No request yet'
        : 'Last request: ${_routeSpoken(last.actualRoute)}, '
              'reason ${last.escalationReason.name}, '
              '${last.latencyMs} milliseconds';

    return EditorialCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Hybrid Routing Inspector',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          Semantics(
            container: true,
            label: summary,
            excludeSemantics: true,
            child: Row(
              children: [
                if (last != null) ...[
                  _RouteLabel(route: last.actualRoute),
                  const SizedBox(width: AppSpacing.xs),
                ],
                Expanded(
                  child: Text(
                    last == null
                        ? summary
                        : '${last.escalationReason.name}, '
                              '${last.latencyMs} ms',
                    style: AppTypography.tabular(),
                  ),
                ),
              ],
            ),
          ),
          if (widget.compact) ...[
            const SizedBox(height: AppSpacing.xs),
            AccessibleControl(
              label: 'Routing details',
              icon: _expanded ? Icons.expand_less : Icons.expand_more,
              selected: _expanded,
              stateText: _expanded ? 'Expanded' : 'Collapsed',
              onPressed: () => setState(() => _expanded = !_expanded),
            ),
          ],
          if (showBody) ...[
            const SizedBox(height: AppSpacing.sm),
            _InfoRow(
              label: 'On-device model',
              value: onDeviceStatus == null
                  ? 'unknown'
                  : _statusText(onDeviceStatus),
              icon: _statusIcon(onDeviceStatus),
            ),
            if (inspector.modelState != null)
              _InfoRow(
                label: 'Model download',
                value: _downloadText(inspector.modelState!),
                icon: Icons.download,
              ),
            _InfoRow(
              label: 'Inference mode',
              value: modeText,
              icon: Icons.tune,
            ),
            if (last != null) ...[
              _InfoRow(
                label: 'Requested mode',
                value: last.requestedMode.name,
                icon: Icons.input,
              ),
              _InfoRow(
                label: 'Cloud model',
                value: last.cloudModel.isEmpty ? 'none' : last.cloudModel,
                icon: Icons.cloud_queue,
              ),
              _InfoRow(
                label: 'App Check',
                value: last.appCheckProvider.name,
                icon: Icons.verified_user,
              ),
              _InfoRow(
                label: 'AI backend',
                value: last.aiBackend,
                icon: Icons.dns,
              ),
            ] else
              _InfoRow(
                label: 'Cloud model',
                value: config.cloudFallbackModel,
                icon: Icons.cloud_queue,
              ),
            const SizedBox(height: AppSpacing.sm),
            Text('History', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xxs),
            _History(events: inspector.history.oldestFirst.reversed.toList()),
          ],
        ],
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.events});

  final List<RouteEvent> events;

  @override
  Widget build(BuildContext context) {
    if (events.isEmpty) {
      return const Text('No route events yet');
    }
    final shown = events.length > 20 ? events.sublist(0, 20) : events;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 320),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: shown.length,
        itemBuilder: (context, i) {
          final e = shown[i];
          return Semantics(
            container: true,
            label:
                'Request: ${_routeSpoken(e.actualRoute)}, '
                'reason ${e.escalationReason.name}, '
                '${e.latencyMs} milliseconds',
            excludeSemantics: true,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppSpacing.touchMin),
              child: Row(
                children: [
                  Expanded(child: _RouteLabel(route: e.actualRoute)),
                  Expanded(child: Text(e.escalationReason.name)),
                  Text(
                    '${e.latencyMs} ms',
                    style: AppTypography.tabular(),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Icon plus text chip for a route. Color is never the only cue.
class _RouteLabel extends StatelessWidget {
  const _RouteLabel({required this.route});

  final RouteKind route;

  @override
  Widget build(BuildContext context) {
    final source = switch (route) {
      RouteKind.onDevice => InferenceSource.onDevice,
      RouteKind.inCloud => InferenceSource.inCloud,
      RouteKind.deepVerifyCloud => InferenceSource.deepVerifyCloud,
      RouteKind.deterministicFallback => InferenceSource.deterministicFallback,
    };
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: StatusChip.fromStyle(routeChipStyle(source)),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    return Semantics(
      container: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: palette.isHighContrast ? palette.outline : palette.hairline,
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: palette.inkSecondary),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                label,
                style: AppTypography.body.copyWith(color: palette.inkSecondary),
              ),
            ),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: AppTypography.tabular(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _routeSpoken(RouteKind r) => switch (r) {
  RouteKind.onDevice => 'on-device',
  RouteKind.inCloud => 'cloud',
  RouteKind.deepVerifyCloud => 'deep verify',
  RouteKind.deterministicFallback => 'offline fallback',
};

String _statusText(OnDeviceStatus s) => switch (s) {
  OnDeviceStatus.AVAILABLE => 'AVAILABLE',
  OnDeviceStatus.DOWNLOADABLE => 'DOWNLOADABLE',
  OnDeviceStatus.DOWNLOADING => 'DOWNLOADING',
  OnDeviceStatus.UNAVAILABLE => 'UNAVAILABLE',
};

IconData _statusIcon(OnDeviceStatus? s) => switch (s) {
  OnDeviceStatus.AVAILABLE => Icons.check_circle,
  OnDeviceStatus.DOWNLOADABLE => Icons.download_for_offline,
  OnDeviceStatus.DOWNLOADING => Icons.downloading,
  OnDeviceStatus.UNAVAILABLE => Icons.block,
  null => Icons.help_outline,
};

String _downloadText(OnDeviceModelEvent m) {
  final state = switch (m.download) {
    OnDeviceDownloadState.none => 'not started',
    OnDeviceDownloadState.downloadStarted => 'started',
    OnDeviceDownloadState.downloadInProgress => 'in progress',
    OnDeviceDownloadState.downloadCompleted => 'completed',
    OnDeviceDownloadState.downloadFailed => 'failed',
  };
  return m.bytesDownloaded > 0 ? '$state, ${m.bytesDownloaded} bytes' : state;
}

import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_spacing.dart';
import 'accessible_control.dart';

/// "Camera permission needed" state for the camera area. Icon plus text, an
/// "Allow camera" control and, when the system no longer shows the dialog
/// ([permanentlyDenied]), an "Open app settings" control. No spinner.
class CameraPermissionPanel extends StatelessWidget {
  const CameraPermissionPanel({
    super.key,
    required this.permanentlyDenied,
    required this.onAllowCamera,
    required this.onOpenSettings,
  });

  final bool permanentlyDenied;
  final VoidCallback onAllowCamera;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  container: true,
                  liveRegion: true,
                  label: permanentlyDenied
                      ? 'Camera permission needed. Open app settings to allow the camera.'
                      : 'Camera permission needed.',
                  excludeSemantics: true,
                  child: Column(
                    children: [
                      Icon(Icons.no_photography,
                          size: 48, color: palette.textPrimary),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Camera permission needed',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: palette.textPrimary,
                            fontWeight: FontWeight.w700),
                      ),
                      if (permanentlyDenied) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          'Allow the camera in the app settings.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: palette.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (!permanentlyDenied)
                  AccessibleControl(
                    label: 'Allow camera',
                    icon: Icons.videocam,
                    stateText: 'Needed',
                    edgeAction: true,
                    onPressed: onAllowCamera,
                  )
                else ...[
                  AccessibleControl(
                    label: 'Open app settings',
                    icon: Icons.settings,
                    stateText: 'Needed',
                    edgeAction: true,
                    onPressed: onOpenSettings,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  AccessibleControl(
                    label: 'Allow camera',
                    icon: Icons.videocam,
                    stateText: 'Check again',
                    edgeAction: true,
                    onPressed: onAllowCamera,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

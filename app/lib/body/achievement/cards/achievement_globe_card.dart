import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memolanes/body/achievement/shared/achievement_common.dart';
import 'package:memolanes/body/time_machine/time_machine_glass_surface.dart';
import 'package:memolanes/common/journey_kind_visuals.dart';
import 'package:memolanes/constants/app_typography.dart';
import 'package:memolanes/src/rust/journey_header.dart';
import 'package:memolanes/theme/app_colors.dart';

class AchievementGlobeCard extends StatelessWidget {
  const AchievementGlobeCard({
    super.key,
    required this.title,
    required this.ground,
    required this.km2,
    required this.selected,
    required this.onToggle,
    required this.onCapture,
  });

  final String title;
  final bool ground;
  final double? km2;
  final bool selected;
  final VoidCallback onToggle;
  final VoidCallback? onCapture;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final accent = ground ? colors.deepGreen : colors.achievementGoldColor;
    final area = km2 == null ? null : formatArea(context, km2!);
    final value = area == null ? '—' : '${area.value} ${area.unit}';
    return TimeMachineGlassSurface(
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            Semantics(
              checked: selected,
              label: '$title, $value',
              hint: context.tr('achievement.globe.toggle_tracks'),
              child: InkWell(
                onTap: onToggle,
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 28),
                          child: JourneyKindIcon(
                            kind: ground
                                ? JourneyKind.defaultKind
                                : JourneyKind.flight,
                            size: 17,
                            color: accent,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          title,
                          style: AppTypography.label.copyWith(
                            color: colors.mutedInkColor,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  value,
                                  style: AppTypography.metricTitle.copyWith(
                                    color: colors.inkColor,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              selected
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 19,
                              color: selected ? accent : colors.subtleInkColor,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                tooltip: context.tr('achievement.globe.capture', args: [title]),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                color: colors.deepGreen,
                onPressed: onCapture,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:memolanes/body/journey/compact_journey_info_card.dart';
import 'package:memolanes/constants/app_typography.dart';
import 'package:memolanes/theme/app_colors.dart';

/// Floating browser panel shared by Journeys and Achievements.
class MapPickerCard extends StatelessWidget {
  const MapPickerCard({
    super.key,
    required this.title,
    required this.icon,
    this.trailing,
    this.loading = false,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget? trailing;
  final bool loading;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return JourneyInfoPanelSurface(
      backgroundAlpha: 0.76,
      child: Stack(
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 9, 8),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: colors.softGreen,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 17, color: colors.deepGreen),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: AppTypography.surfaceTitle.copyWith(
                          color: colors.deepGreen,
                        ),
                      ),
                    ),
                    ?trailing,
                    const SizedBox(width: 9),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.lineColor.withValues(alpha: .9)),
              Flexible(fit: FlexFit.loose, child: child),
            ],
          ),
          if (loading)
            Positioned.fill(
              child: ColoredBox(
                color: colors.surfaceColor.withValues(alpha: .42),
                child: Center(
                  child: CircularProgressIndicator(color: colors.deepGreen),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

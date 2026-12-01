import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memolanes/body/achievement/achievement_region_explorer_controller.dart';
import 'package:memolanes/body/achievement/achievement_region_sort.dart';
import 'package:memolanes/body/achievement/shared/achievement_common.dart';
import 'package:memolanes/constants/app_typography.dart';
import 'package:memolanes/src/rust/api/achievement.dart' show GeoEntityId;
import 'package:memolanes/theme/app_colors.dart';

class AchievementRegionRanking extends StatelessWidget {
  const AchievementRegionRanking({
    super.key,
    required this.stage,
    required this.worldview,
    required this.sort,
    required this.onSort,
    required this.onSelected,
  });

  final RegionCardLevel stage;
  final String worldview;
  final AchievementRegionSort sort;
  final ValueChanged<AchievementRegionSort> onSort;
  final ValueChanged<GeoEntityId> onSelected;

  @override
  Widget build(BuildContext context) {
    final entries = stage.rows.entries.toList(growable: false);
    final showFlags = stage.parent == null;
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight * .5),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: constraints.maxWidth,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: AchievementRegionSortControl(
                    value: sort,
                    onChanged: onSort,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              key: PageStorageKey((stage.parent, sort)),
              primary: false,
              padding: const EdgeInsets.only(bottom: 6),
              itemCount: entries.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, indent: 16, endIndent: 16),
              itemBuilder: (context, index) {
                final row = entries[index];
                return AchievementRegionRankTile(
                  rank: index + 1,
                  showIcon: showFlags,
                  item: RegionAreaSummary.fromEntity(
                    row.value,
                    worldview,
                    showFlag: showFlags,
                  ),
                  selected: row.key == stage.selected,
                  onTap: () => onSelected(row.key),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class AchievementRegionSortControl extends StatelessWidget {
  const AchievementRegionSortControl({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final AchievementRegionSort value;
  final ValueChanged<AchievementRegionSort> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<AchievementRegionSort>(
      expandedInsets: EdgeInsets.zero,
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: AchievementRegionSort.area,
          label: Text(context.tr('achievement.region_list.sort_area')),
        ),
        ButtonSegment(
          value: AchievementRegionSort.coverage,
          label: Text(context.tr('achievement.region_list.sort_coverage')),
        ),
      ],
      selected: {value},
      onSelectionChanged: (selected) => onChanged(selected.first),
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return context.appColors.softGreen;
          }
          return context.appColors.surfaceColor;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return context.appColors.deepGreen;
          }
          return context.appColors.mutedInkColor;
        }),
        side: WidgetStatePropertyAll(
          BorderSide(color: context.appColors.lineColor),
        ),
        textStyle: const WidgetStatePropertyAll(AppTypography.label),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

class AchievementRegionRankTile extends StatelessWidget {
  const AchievementRegionRankTile({
    super.key,
    required this.item,
    required this.showIcon,
    required this.selected,
    required this.onTap,
    required this.rank,
  });

  final RegionAreaSummary item;
  final bool showIcon;
  final bool selected;
  final VoidCallback onTap;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final area = item.formattedArea(context);
    final coverage = Text(
      item.coverageText,
      style: AppTypography.label.copyWith(
        color: context.appColors.mutedInkColor,
      ),
    );
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                '$rank',
                style: AppTypography.label.copyWith(
                  color: context.appColors.mutedInkColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (showIcon) ...[
            item.flagCountryCode == null
                ? Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: context.appColors.softGreen,
                      border: Border.all(color: context.appColors.lineColor),
                    ),
                    child: Icon(
                      Icons.public_rounded,
                      color: context.appColors.deepGreen,
                      size: 23,
                    ),
                  )
                : AchievementCountryFlagBadge(
                    countryCode: item.flagCountryCode!,
                  ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.subpageTitle.copyWith(
                          color: context.appColors.inkColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(child: _RegionAreaText(area: area)),
                  ],
                ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      child: AchievementProgressLine(
                        progress: item.progress,
                        accent: context.appColors.primaryGreen,
                        height: 6,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: coverage,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Material(
      type: selected ? MaterialType.canvas : MaterialType.transparency,
      color: selected ? context.appColors.softGreen : null,
      child: Semantics(
        container: true,
        button: true,
        selected: selected,
        label: context.tr(
          'achievement.region_explorer.select',
          args: [item.name],
        ),
        child: InkWell(onTap: onTap, child: content),
      ),
    );
  }
}

class _RegionAreaText extends StatelessWidget {
  const _RegionAreaText({required this.area});

  final FormattedArea area;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            area.value,
            style: AppTypography.subpageTitle.copyWith(
              color: context.appColors.inkColor,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsets.only(bottom: 1),
            child: Text(
              area.unit,
              style: AppTypography.micro.copyWith(
                color: context.appColors.mutedInkColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:math' as math;
import 'dart:ui' as ui show TextDirection;

import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memolanes/body/achievement/achievement_region_area_list_page.dart';
import 'package:memolanes/body/achievement/achievement_region_explorer_controller.dart';
import 'package:memolanes/body/achievement/achievement_region_sort.dart';
import 'package:memolanes/body/achievement/shared/achievement_common.dart';
import 'package:memolanes/body/journey/compact_journey_info_card.dart';
import 'package:memolanes/common/app_haptics.dart';
import 'package:memolanes/constants/app_typography.dart';
import 'package:memolanes/src/rust/api/achievement.dart' show GeoEntityId;
import 'package:memolanes/theme/app_colors.dart';

Future<void> _animateTo(PageController pages, int target) async {
  if (!pages.hasClients || pages.page == target.toDouble()) return;
  await pages.animateToPage(
    target,
    duration: const Duration(milliseconds: 280),
    curve: Curves.easeOutCubic,
  );
}

// Select once a page comes to rest. Partial or reversed drags must leave the
// map on its current region, and programmatic scrolling can cross many peers.
bool _onPageSettled(
  ScrollEndNotification event,
  PageController pages,
  ValueChanged<int> select,
) {
  if (event.depth != 0 || event.metrics is! PageMetrics) return false;
  final page = (event.metrics as PageMetrics).page?.round();
  if (page != null) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (pages.hasClients &&
          !pages.position.isScrollingNotifier.value &&
          (pages.page! - page).abs() < .001) {
        select(page);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
  return false;
}

class AchievementRegionCard extends StatefulWidget {
  const AchievementRegionCard({
    super.key,
    required this.controller,
    required this.worldview,
    required this.rankingOpen,
    required this.onToggleRanking,
    required this.onRankSelected,
  });

  final AchievementRegionExplorerController controller;
  final String worldview;
  final bool rankingOpen;
  final VoidCallback onToggleRanking;
  final ValueChanged<GeoEntityId> onRankSelected;

  @override
  State<AchievementRegionCard> createState() => AchievementRegionCardState();
}

class AchievementRegionCardState extends State<AchievementRegionCard> {
  late final PageController _levels;
  final _rankingStorage = PageStorageBucket();
  late int _depth;
  GeoEntityId? _selection;
  int _motion = 0;
  int? _dragOrigin;

  @override
  void initState() {
    super.initState();
    _depth = widget.controller.depth;
    _selection = widget.controller.selectedId;
    _levels = PageController(initialPage: _depth, keepPage: false);
  }

  @override
  void didUpdateWidget(AchievementRegionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controller = widget.controller;
    if (_depth == controller.depth && _selection == controller.selectedId) {
      return;
    }
    final levelChanged = _depth != controller.depth;
    _depth = controller.depth;
    _selection = controller.selectedId;
    _motion++;
    _dragOrigin = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_levels.hasClients) return;
      if (levelChanged) {
        // A swipe already animated here. A map pick may skip several levels.
        if (_levels.page != _depth.toDouble()) _levels.jumpToPage(_depth);
      } else {
        _animateTo(_levels, _depth);
      }
    });
  }

  @override
  void dispose() {
    _motion++;
    _levels.dispose();
    super.dispose();
  }

  bool back() {
    final depth = widget.controller.depth;
    if (_levels.hasClients && _levels.page! > depth + .001) {
      // The next level can already be visible while its parent outline loads.
      _settleLevel(depth);
      return true;
    }
    if (depth == 0) return false;
    _settleLevel(depth - 1);
    return true;
  }

  int get _lastLevel {
    final controller = widget.controller;
    return controller.depth +
        (controller.rows[controller.selectedId]?.hasChildren == true ? 1 : 0);
  }

  Future<void> _settleLevel(int target) async {
    final motion = ++_motion;
    final controller = widget.controller;
    final depth = controller.depth;
    final selected = controller.selectedId;
    _dragOrigin = null;
    await _animateTo(_levels, target);
    bool atTarget() =>
        mounted &&
        motion == _motion &&
        _levels.hasClients &&
        (_levels.page! - target).abs() < .001;
    if (!atTarget() ||
        controller.depth != depth ||
        controller.selectedId != selected) {
      return;
    }
    if (target < depth) {
      controller.back(toDepth: target);
    } else if (target > depth) {
      await controller.openSelectedChildren(stillRequested: atTarget);
    }
  }

  void _startLevelDrag(DragStartDetails details) {
    _motion++;
    _dragOrigin = _levels.page!.round();
    if (_levels.position.isScrollingNotifier.value) {
      _levels.jumpTo(_levels.position.pixels);
    }
  }

  void _moveLevelDrag(DragUpdateDetails details) {
    final origin = _dragOrigin;
    if (origin == null) return;
    final position = _levels.position;
    final width = position.viewportDimension;
    // Dragging left reveals the child card from the right.
    final pixels = (position.pixels - details.delta.dx).clamp(
      math.max(0, origin - 1) * width,
      math.min(_lastLevel, origin + 1) * width,
    );
    if (pixels != position.pixels) _levels.jumpTo(pixels.toDouble());
  }

  void _endLevelDrag(DragEndDetails details) {
    final origin = _dragOrigin;
    if (origin == null) return;
    final width = _levels.position.viewportDimension;
    final delta = (_levels.page! - origin) * width;
    final pageVelocity = -(details.primaryVelocity ?? 0);
    final step = pageVelocity.abs() >= 350
        ? pageVelocity.sign.toInt()
        : delta.abs() >= math.min(72.0, width * .22)
        ? delta.sign.toInt()
        : 0;
    final target = (origin + step).clamp(0, _lastLevel);
    // A short swipe can select the next level before its card crosses center.
    if (target != _levels.page!.round()) AppHaptics.selection();
    _settleLevel(target);
  }

  Widget _status({
    bool loading = false,
    bool error = false,
    bool hasStats = false,
    bool root = false,
    VoidCallback? onRetry,
  }) {
    return _CardSurface(
      child: loading
          ? const CircularProgressIndicator.adaptive()
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr(
                    error
                        ? 'achievement.region_list.error'
                        : root
                        ? 'achievement.countries.empty'
                        : hasStats
                        ? 'achievement.region_list.region_empty'
                        : 'achievement.region_list.region_unsupported',
                  ),
                  textAlign: TextAlign.center,
                ),
                if (error && onRetry != null)
                  TextButton(
                    onPressed: onRetry,
                    child: Text(context.tr('achievement.region_list.retry')),
                  ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final depth = controller.depth;
    final selected = controller.selectedId;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: _startLevelDrag,
      onHorizontalDragUpdate: _moveLevelDrag,
      onHorizontalDragEnd: _endLevelDrag,
      onHorizontalDragCancel: () {
        if (_dragOrigin case final origin?) {
          _settleLevel(origin.clamp(0, _lastLevel));
        }
      },
      child: PageView.builder(
        controller: _levels,
        physics: const NeverScrollableScrollPhysics(),
        pageSnapping: false,
        reverse: Directionality.of(context) == ui.TextDirection.rtl,
        onPageChanged: (_) {
          if (_dragOrigin != null) AppHaptics.selection();
        },
        itemCount: _lastLevel + 1,
        itemBuilder: (context, level) {
          if (level > depth) {
            return FutureBuilder<RegionCardRows>(
              key: ValueKey(selected),
              future: controller.previewChildren(selected!),
              builder: (context, snapshot) {
                final data = snapshot.data;
                if (data == null || data.unlocked.isEmpty) {
                  return _status(
                    loading: snapshot.connectionState != ConnectionState.done,
                    error: snapshot.hasError,
                    hasStats: data?.hasStats ?? false,
                  );
                }
                final first = data.unlocked.entries.first;
                return _RegionInfo(
                  item: AchievementRegionAreaListItem.fromEntity(
                    first.value,
                    widget.worldview,
                    showFlag: false,
                  ),
                  index: 0,
                  count: data.unlocked.length,
                );
              },
            );
          }
          final stage = controller.cardLevelAt(level);
          if (stage.rows.isEmpty) {
            return _status(
              loading: controller.isLoading,
              error: controller.listError != null,
              hasStats: controller.hasRegionStats,
              root: level == 0,
              onRetry: controller.retryList,
            );
          }
          final ranking = level == depth && widget.rankingOpen
              ? PageStorage(
                  bucket: _rankingStorage,
                  child: _RegionRanking(
                    stage: stage,
                    worldview: widget.worldview,
                    sort: controller.sortMode,
                    onSort: controller.changeSort,
                    onSelected: widget.onRankSelected,
                  ),
                )
              : null;
          if (stage.selected == null && ranking != null) {
            return _CardSurface(ranking: ranking);
          }
          return _SiblingPages(
            key: ValueKey(stage.parent),
            stage: stage,
            worldview: widget.worldview,
            controller: controller,
            active: level == depth,
            ranking: ranking,
            onToggleRanking: widget.onToggleRanking,
          );
        },
      ),
    );
  }
}

class _SiblingPages extends StatefulWidget {
  const _SiblingPages({
    super.key,
    required this.stage,
    required this.worldview,
    required this.controller,
    required this.active,
    required this.ranking,
    required this.onToggleRanking,
  });

  final RegionCardLevel stage;
  final String worldview;
  final AchievementRegionExplorerController controller;
  final bool active;
  final Widget? ranking;
  final VoidCallback onToggleRanking;

  @override
  State<_SiblingPages> createState() => _SiblingPagesState();
}

class _SiblingPagesState extends State<_SiblingPages> {
  late final PageController _pages;
  bool _userPaging = false;
  int get _index => widget.stage.rows.keys.toList().indexWhere(
    (id) => id == widget.stage.selected,
  );

  @override
  void initState() {
    super.initState();
    final index = _index;
    _pages = PageController(
      initialPage: index < 0 ? 0 : index,
      keepPage: false,
    );
  }

  @override
  void didUpdateWidget(_SiblingPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active || widget.ranking != null) _userPaging = false;
    if (oldWidget.stage == widget.stage) return;
    _userPaging = false;
    final closingRanking = oldWidget.ranking != null && widget.ranking == null;
    final reordered = oldWidget.stage.rows != widget.stage.rows;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients || _index < 0) return;
      if (closingRanking || reordered) {
        // Keep the selected ID in view when ranks or viewport height change.
        _pages.jumpToPage(_index);
      } else {
        _animateTo(_pages, _index);
      }
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stage = widget.stage;
    final ids = stage.rows.keys.toList(growable: false);
    final controller = widget.controller;
    return NotificationListener<ScrollNotification>(
      onNotification: (event) {
        if (event.depth != 0) return false;
        if (event is ScrollStartNotification && event.dragDetails != null) {
          _userPaging = true;
        }
        if (event is! ScrollEndNotification) return false;
        _userPaging = false;
        return _onPageSettled(event, _pages, (index) {
          if (!mounted ||
              !widget.active ||
              controller.parent != stage.parent ||
              controller.rows != stage.rows ||
              controller.selectedId != stage.selected ||
              index >= ids.length) {
            return;
          }
          if (ids[index] != stage.selected) controller.select(ids[index]);
        });
      },
      child: PageView.builder(
        controller: _pages,
        scrollDirection: Axis.vertical,
        physics: widget.ranking != null
            ? const NeverScrollableScrollPhysics()
            : null,
        onPageChanged: (_) {
          if (_userPaging && widget.active && widget.ranking == null) {
            AppHaptics.selection();
          }
        },
        itemCount: ids.length,
        itemBuilder: (context, index) {
          final id = ids[index];
          final entity = stage.rows[id]!;
          final current = widget.active && id == stage.selected;
          final missingOutline =
              current &&
              controller.outline == null &&
              !controller.isGeometryLoading;
          return _RegionInfo(
            item: AchievementRegionAreaListItem.fromEntity(
              entity,
              widget.worldview,
              showFlag: stage.parent == null,
            ),
            index: index,
            count: ids.length,
            onToggleRanking: current ? widget.onToggleRanking : null,
            ranking: current ? widget.ranking : null,
            missingOutline: missingOutline,
            onRetry: missingOutline && controller.geometryError != null
                ? controller.retrySelectedGeometry
                : null,
          );
        },
      ),
    );
  }
}

class _RegionRanking extends StatelessWidget {
  const _RegionRanking({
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
                return AchievementRegionAreaListTile(
                  rank: index + 1,
                  showIcon: showFlags,
                  item: AchievementRegionAreaListItem.fromEntity(
                    row.value,
                    worldview,
                    showFlag: showFlags,
                    selected: row.key == stage.selected,
                    onTap: () => onSelected(row.key),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CardSurface extends StatelessWidget {
  const _CardSurface({this.child, this.ranking})
    : assert(child != null || ranking != null);
  final Widget? child;
  final Widget? ranking;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    child: JourneyInfoPanelSurface(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (child == null) return ranking!;
          final summary = FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: constraints.maxWidth,
              child: Center(child: child),
            ),
          );
          if (ranking == null) return Center(child: summary);
          return Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * .65,
                ),
                child: summary,
              ),
              const Divider(height: 1),
              Expanded(child: ranking!),
            ],
          );
        },
      ),
    ),
  );
}

class _RegionInfo extends StatelessWidget {
  const _RegionInfo({
    required this.item,
    required this.index,
    required this.count,
    this.onToggleRanking,
    this.ranking,
    this.missingOutline = false,
    this.onRetry,
  });

  final AchievementRegionAreaListItem item;
  final int index;
  final int count;
  final Widget? ranking;
  final bool missingOutline;
  final VoidCallback? onToggleRanking, onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final info = item.unlockInfo(context);
    return _CardSurface(
      ranking: ranking,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (item.flagCountryCode case final code?) ...[
                  AchievementCountryFlagBadge(
                    countryCode: code,
                    size: 30,
                    flagSize: 26,
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    item.name,
                    style: AppTypography.surfaceTitle.copyWith(
                      color: colors.deepGreen,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  onPressed: onToggleRanking,
                  color: colors.deepGreen,
                  tooltip: context.tr(
                    ranking == null
                        ? 'achievement.globe.expand_ranking'
                        : 'achievement.globe.collapse_ranking',
                  ),
                  icon: Icon(
                    ranking == null
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Metric(
                  label: context.tr('achievement.globe.visited'),
                  value: info.visitedArea,
                ),
                _Metric(
                  label: context.tr('achievement.globe.total'),
                  value: info.totalArea,
                ),
                _Metric(
                  label: context.tr('achievement.region_list.sort_coverage'),
                  value: info.coverage,
                ),
              ],
            ),
            const SizedBox(height: 8),
            AchievementProgressLine(
              progress: item.progress,
              accent: colors.deepGreen,
              height: 4,
            ),
            Row(
              children: [
                Expanded(
                  child: missingOutline
                      ? Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              context.tr(
                                onRetry == null
                                    ? 'achievement.region_explorer.unavailable'
                                    : 'achievement.region_explorer.error',
                              ),
                              style: AppTypography.caption,
                            ),
                            if (onRetry != null)
                              TextButton(
                                onPressed: onRetry,
                                child: Text(
                                  context.tr('achievement.region_list.retry'),
                                ),
                              ),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
                Text(
                  '${index + 1} / $count',
                  style: AppTypography.caption.copyWith(
                    color: colors.mutedInkColor,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.caption.copyWith(
              color: context.appColors.mutedInkColor,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTypography.itemTitle.copyWith(
                color: context.appColors.inkColor,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

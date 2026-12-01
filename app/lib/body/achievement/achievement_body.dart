import 'dart:async';
import 'dart:math' as math;

import 'package:memolanes/theme/app_colors.dart';

import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memolanes/body/achievement/cards/achievement_coming_soon_card.dart';
import 'package:memolanes/body/achievement/cards/achievement_countries_card.dart';
import 'package:memolanes/body/achievement/cards/achievement_source_card.dart';
import 'package:memolanes/body/achievement/cards/achievement_globe_card.dart';
import 'package:memolanes/body/map/overlay/map_picker_card.dart';
import 'package:memolanes/body/time_machine/time_machine_glass_surface.dart';
import 'package:memolanes/body/map/screenshot/map_screenshot_flow.dart';
import 'package:memolanes/body/achievement/shared/achievement_common.dart';
import 'package:memolanes/common/achievement_stats_store.dart';
import 'package:memolanes/common/component/cards/option_card.dart';
import 'package:memolanes/common/app_layout.dart';
import 'package:memolanes/common/component/map_overlay_panel.dart';
import 'package:memolanes/common/component/shared_map_host.dart';
import 'package:memolanes/common/gps_manager.dart';
import 'package:memolanes/common/log.dart';
import 'package:memolanes/src/rust/achievement/layer.dart';
import 'package:memolanes/src/rust/api/achievement.dart' as api;
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:memolanes/constants/app_typography.dart';
import 'package:memolanes/constants/style_constants.dart';
import 'package:provider/provider.dart';

class AchievementBody extends StatefulWidget {
  const AchievementBody({
    super.key,
    required this.sharedMap,
    required this.onOpenCountry,
    required this.onOpenExplorer,
    this.attribution,
  });

  final VoidCallback onOpenExplorer;
  final Widget? attribution;
  final SharedMapController sharedMap;
  final ValueChanged<api.GeoEntityId> onOpenCountry;

  @override
  State<AchievementBody> createState() => _AchievementBodyState();
}

class _AchievementBodyState extends State<AchievementBody> {
  GpsManager? _gpsManager;
  StreamSubscription<void>? _journeyFinalizedSub;
  bool _expanded = false;
  bool _rendererReady = false;
  bool _layerError = false;
  int _layerRequest = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refreshStats();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final gpsManager = context.read<GpsManager>();
    if (_gpsManager != gpsManager) {
      _journeyFinalizedSub?.cancel();
      _gpsManager = gpsManager;
      _journeyFinalizedSub = gpsManager.journeyFinalized.listen((_) {
        if (!mounted) return;
        _refreshStats();
      });
    }
  }

  @override
  void dispose() {
    _journeyFinalizedSub?.cancel();
    super.dispose();
  }

  void _refreshStats() {
    context.read<AchievementStatsStore>().refresh();
    unawaited(_refreshLayers());
  }

  Future<void> _refreshLayers() async {
    final request = ++_layerRequest;
    setState(() {
      _rendererReady = false;
      _layerError = false;
    });
    final layer = switch ((
      widget.sharedMap.groundVisible,
      widget.sharedMap.flightVisible,
    )) {
      (true, true) => AchievementLayer.all,
      (true, false) => AchievementLayer.default_,
      (false, true) => AchievementLayer.flight,
      (false, false) => null,
    };
    try {
      final renderer = await api.achievementMapRenderer(layer: layer);
      if (!mounted || request != _layerRequest) return;
      widget.sharedMap.achievementRenderer = renderer;
      setState(() => _rendererReady = true);
    } catch (error, stack) {
      if (!mounted || request != _layerRequest) return;
      log.error('Loading achievement tracks failed: $error', stack);
      setState(() => _layerError = true);
    }
  }

  Future<void> _capture(String title, double km2) {
    final area = formatArea(context, km2);
    return showMapScreenshotPreview(
      context,
      map: widget.sharedMap.mapKey.currentState,
      isActive: () =>
          mounted && widget.sharedMap.scene == SharedMapScene.overview,
      globeAreaCaption: '$title  ${area.value} ${area.unit}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final ongoing = context.select(
      (GpsManager gps) => gps.recordingStatus != GpsRecordingStatus.none,
    );
    final stats = context.watch<AchievementStatsStore>().stats;
    final layout = AppLayoutScope.of(context);
    final region = layout.controlRegion;
    final bottom =
        layout.navigationAxis == Axis.horizontal &&
            !layout.navigationBounds.isEmpty
        ? math.min(region.bottom, layout.navigationBounds.top)
        : region.bottom;
    Widget card(bool ground) {
      final title = context.tr(
        'achievement.globe.${ground ? 'ground' : 'flight'}',
      );
      final km2 = ground ? stats?.groundKm2 : stats?.flightKm2;
      return Expanded(
        child: AchievementGlobeCard(
          title: title,
          ground: ground,
          km2: km2,
          selected: ground
              ? widget.sharedMap.groundVisible
              : widget.sharedMap.flightVisible,
          onToggle: () {
            if (ground) {
              widget.sharedMap.groundVisible = !widget.sharedMap.groundVisible;
            } else {
              widget.sharedMap.flightVisible = !widget.sharedMap.flightVisible;
            }
            unawaited(_refreshLayers());
          },
          onCapture: km2 != null && _rendererReady
              ? () => _capture(title, km2)
              : null,
        ),
      );
    }

    final accent = context.appColors.deepGreen;
    final summary = Positioned(
      left: region.left + 12,
      right: layout.size.width - region.right + 12,
      top: region.top + 8,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: StyleConstants.pageContentMaxWidth,
          ),
          child: PointerInterceptor(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [card(true), const SizedBox(width: 8), card(false)],
            ),
          ),
        ),
      ),
    );
    final overview = Stack(
      key: const ValueKey('achievement-globe-overview'),
      children: [
        Positioned(
          left: region.left + 12,
          right: layout.size.width - region.right + 12,
          bottom: layout.size.height - bottom + 8,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_layerError)
                    _GlobeButton(
                      icon: Icons.refresh_rounded,
                      label: context.tr('achievement.globe.retry_tracks'),
                      onPressed: _refreshLayers,
                    ),
                  _GlobeButton(
                    icon: Icons.keyboard_arrow_up_rounded,
                    label: context.tr('achievement.globe.more'),
                    onPressed: () => setState(() => _expanded = true),
                  ),
                ],
              ),
              if (widget.attribution case final attribution?)
                Align(
                  alignment: Alignment.bottomRight,
                  child: PointerInterceptor(child: attribution),
                ),
            ],
          ),
        ),
      ],
    );
    final picker = Stack(
      key: const ValueKey('achievement-picker'),
      children: [
        if (widget.attribution case final attribution?)
          Positioned(
            right: layout.size.width - layout.pickerBounds.right,
            bottom: layout.size.height - layout.pickerBounds.top + 6,
            child: PointerInterceptor(child: attribution),
          ),
        MapOverlayPanel.picker(
          child: PointerInterceptor(
            child: MapPickerCard(
              icon: Icons.emoji_events_outlined,
              title: context.tr('achievement.title'),
              trailing: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: accent),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
                label: Text(context.tr('achievement.globe.less')),
                onPressed: () => setState(() => _expanded = false),
              ),
              child: ListView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: [
                  AchievementCountriesCard(
                    onOpenExplorer: widget.onOpenExplorer,
                    onOpenCountry: widget.onOpenCountry,
                  ),
                  if (ongoing) const _OngoingJourneyBanner(),
                  const Divider(height: 1),
                  const _AchievementStatsCards(),
                  const Divider(height: 1),
                  const AchievementComingSoonCard(),
                ],
              ),
            ),
          ),
        ),
      ],
    );
    final panelSpace = layout.pickerBounds.top - region.top;
    // Keep the track and camera controls available above the picker whenever
    // both rows fit, including with larger system text.
    final showSummary =
        !_expanded ||
        panelSpace >= 36 + MediaQuery.textScalerOf(context).scale(100);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (showSummary) summary,
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, .04),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [
              for (final child in previous) IgnorePointer(child: child),
              ?current,
            ],
          ),
          child: _expanded ? picker : overview,
        ),
      ],
    );
  }
}

class _GlobeButton extends StatelessWidget {
  const _GlobeButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => PointerInterceptor(
    child: TimeMachineGlassSurface(
      borderRadius: BorderRadius.circular(24),
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: context.appColors.deepGreen,
          textStyle: AppTypography.compactButton,
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label),
      ),
    ),
  );
}

class _AchievementStatsCards extends StatelessWidget {
  const _AchievementStatsCards();

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AchievementStatsStore>();
    final stats = store.stats;

    if (stats == null) {
      if (store.isAreaStatsLoading) {
        return const _SourceSkeletonCard();
      }
      if (store.areaStatsError != null) {
        return const _AchievementStatsErrorCard();
      }
      return const SizedBox.shrink();
    }

    return AchievementSourceCard(stats: stats);
  }
}

class _AchievementStatsErrorCard extends StatelessWidget {
  const _AchievementStatsErrorCard();

  @override
  Widget build(BuildContext context) {
    return OptionCard(
      embedded: true,
      useSafeArea: false,
      children: [
        Padding(
          padding: achievementCardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AchievementCardTitleRow(
                title: context.tr('achievement.source.title'),
                info: context.tr('achievement.source.overlap_note'),
              ),
              const SizedBox(height: 12),
              Text(
                context.tr('achievement.source.error'),
                style: AppTypography.body.copyWith(
                  color: context.appColors.mutedInkColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SourceSkeletonCard extends StatelessWidget {
  const _SourceSkeletonCard();

  @override
  Widget build(BuildContext context) {
    return OptionCard.builder(
      embedded: true,
      useSafeArea: false,
      contentBuilder: (context, constraints) {
        final compact = constraints.maxWidth < 470;
        return [
          Padding(
            padding: achievementCardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AchievementSkeletonBlock(width: 96, height: 22),
                const SizedBox(height: 12),
                const AchievementSkeletonBlock(width: 220, height: 14),
                SizedBox(height: compact ? 16 : 18),
                _TotalAreaSkeleton(compact: compact),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(child: _SourceMetricSkeleton(compact: compact)),
                    SizedBox(width: compact ? 8 : 18),
                    AchievementSkeletonBlock(
                      width: compact ? 24 : 38,
                      height: 30,
                    ),
                    SizedBox(width: compact ? 8 : 18),
                    Expanded(child: _SourceMetricSkeleton(compact: compact)),
                  ],
                ),
              ],
            ),
          ),
        ];
      },
    );
  }
}

class _TotalAreaSkeleton extends StatelessWidget {
  const _TotalAreaSkeleton({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: compact
          ? const EdgeInsets.fromLTRB(12, 12, 12, 14)
          : const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: context.appColors.canvasColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.appColors.lineColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AchievementSkeletonBlock(width: 16, height: 16, radius: 999),
              SizedBox(width: 6),
              AchievementSkeletonBlock(width: 86, height: 13),
            ],
          ),
          SizedBox(height: compact ? 10 : 12),
          const AchievementSkeletonBlock(width: 186, height: 52),
        ],
      ),
    );
  }
}

class _SourceMetricSkeleton extends StatelessWidget {
  const _SourceMetricSkeleton({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: compact
          ? const EdgeInsets.fromLTRB(10, 12, 10, 12)
          : const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: context.appColors.canvasColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.appColors.lineColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AchievementSkeletonBlock(
                width: compact ? 44 : 76,
                height: compact ? 44 : 76,
                radius: 999,
              ),
              SizedBox(width: compact ? 8 : 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AchievementSkeletonBlock(
                      width: compact ? 58 : 72,
                      height: 14,
                    ),
                    const SizedBox(height: 8),
                    AchievementSkeletonBlock(
                      width: compact ? 74 : 96,
                      height: 28,
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 10 : 12),
          const AchievementSkeletonBlock(width: 88, height: 13),
          SizedBox(height: compact ? 10 : 12),
          AchievementSkeletonBlock(
            width: double.infinity,
            height: compact ? 6 : 8,
          ),
        ],
      ),
    );
  }
}

class _OngoingJourneyBanner extends StatelessWidget {
  const _OngoingJourneyBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: context.appColors.warningSurfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: context.appColors.achievementGoldColor.withValues(alpha: 0.14),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: context.appColors.achievementGoldColor,
            size: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('achievement.ongoing.title'),
                  style: AppTypography.itemTitle.copyWith(
                    color: context.appColors.inkColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  context.tr('achievement.ongoing.description'),
                  style: AppTypography.caption.copyWith(
                    color: context.appColors.mutedInkColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

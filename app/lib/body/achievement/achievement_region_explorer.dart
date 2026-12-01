import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memolanes/body/achievement/achievement_region_explorer_controller.dart';
import 'package:memolanes/body/achievement/cards/achievement_region_card.dart';
import 'package:memolanes/body/achievement/shared/achievement_common.dart';
import 'package:memolanes/body/map/screenshot/map_screenshot_flow.dart';
import 'package:memolanes/common/app_layout.dart';
import 'package:memolanes/common/component/base_map_webview.dart';
import 'package:memolanes/common/component/capsule_style_bar_content.dart';
import 'package:memolanes/common/component/capsule_style_overlay_app_bar.dart';
import 'package:memolanes/common/component/map_controls/map_copyright_button.dart';
import 'package:memolanes/common/component/map_controls/screenshot_button.dart';
import 'package:memolanes/common/component/shared_map_host.dart';
import 'package:memolanes/common/region_preference.dart';
import 'package:memolanes/src/rust/api/achievement.dart' show GeoEntityId;
import 'package:memolanes/theme/app_colors.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

class AchievementRegionExplorer extends StatefulWidget {
  const AchievementRegionExplorer({
    super.key,
    this.createController,
    this.initialCountry,
    required this.readMap,
    required this.mapBuilder,
    this.attribution,
    required this.onClose,
  });

  final VoidCallback onClose;
  final GeoEntityId? initialCountry;
  final BaseMapWebviewState? Function() readMap;
  final Widget? attribution;
  final AchievementRegionExplorerController Function()? createController;
  final Widget Function(BuildContext, AchievementRegionMapState) mapBuilder;

  @override
  State<AchievementRegionExplorer> createState() =>
      AchievementRegionExplorerState();
}

class AchievementRegionExplorerState extends State<AchievementRegionExplorer> {
  // Match the upstream map's unpositioned camera.
  static const MapView _initialView = (lng: 0, lat: 0, zoom: 2);
  final _cardKey = GlobalKey<AchievementRegionCardState>();
  bool _rankingOpen = false;
  bool _takingScreenshot = false;
  late final AchievementRegionExplorerController _controller;
  late final int _openedCameraRevision;
  GeoEntityId? _previousParent;

  @override
  void initState() {
    super.initState();
    _controller =
        widget.createController?.call() ??
        AchievementRegionExplorerController(
          worldviewManager: WorldviewManager.instance,
        );
    _controller.openRoot(
      initialSelection: widget.initialCountry,
      selectFirst: widget.initialCountry != null,
    );
    _openedCameraRevision = _controller.initialCameraRevision;
    _controller.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onStateChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    setState(() {
      if (_previousParent != _controller.parent ||
          _controller.selectedId == null) {
        _rankingOpen = false;
      }
      _previousParent = _controller.parent;
    });
  }

  /// Handles the system back action within the region hierarchy.
  void requestBack() {
    if (_rankingOpen) {
      setState(() => _rankingOpen = false);
      return;
    }
    if (_cardKey.currentState?.back() == true || _controller.back()) return;
    if (widget.initialCountry == null && _controller.selectedId != null) {
      _controller.showCountryRanking();
      return;
    }
    widget.onClose();
  }

  Future<void> selectAt(MapCoordinate point) async {
    final previous = _controller.selectedId;
    await _controller.selectAt(lng: point.lng, lat: point.lat);
    if (mounted && _rankingOpen && _controller.selectedId != previous) {
      setState(() => _rankingOpen = false);
    }
  }

  Future<void> _takeScreenshot() async {
    if (_takingScreenshot || ModalRoute.of(context)?.isCurrent != true) return;
    final id = _controller.selectedId;
    final worldview = _controller.worldviewManager.currentWorldview;
    final entity =
        _controller.rows[id] ??
        (id == _controller.parent ? _controller.parentEntity : null);
    final info = entity == null
        ? null
        : RegionAreaSummary.fromEntity(
            entity,
            worldview.id,
            showFlag: false,
          ).unlockInfo(context);
    setState(() => _takingScreenshot = true);
    try {
      await showMapScreenshotPreview(
        context,
        map: widget.readMap(),
        isActive: () =>
            mounted &&
            ModalRoute.of(context)?.isCurrent == true &&
            _controller.selectedId == id &&
            _controller.worldviewManager.currentWorldview == worldview,
        regionUnlock: info,
      );
    } finally {
      if (mounted) setState(() => _takingScreenshot = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final worldview = _controller.worldviewManager.currentWorldview.id;
    final parent = _controller.parentEntity;
    final showRanking =
        _rankingOpen ||
        (widget.initialCountry == null &&
            parent == null &&
            _controller.selectedId == null);
    final title =
        parent?.displayName(worldview) ??
        context.tr('achievement.region_list.country_title');
    return _ExplorerLayout(
      title: title,
      onBack: widget.onClose,
      camera: MapScreenshotButton(
        onPressed: _takeScreenshot,
        busy: _takingScreenshot,
      ),
      body: SafeArea(
        top: false,
        child: AppLayoutBuilder(
          builder: (context, layout) {
            final area = layout.controlRegion;
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final width = math.min(480.0, math.max(0.0, area.width - 24));
            final compactHeight = math.min(
              area.height * .55,
              152.0 + 84 * math.max(0.0, scale - 1),
            );
            final height = showRanking
                ? math.max(
                    compactHeight,
                    math.min(
                      area.height * .72,
                      (_controller.selectedId == null ? 0 : compactHeight) +
                          64.0 +
                          _controller.rows.length * 76.0,
                    ),
                  )
                : compactHeight;
            final occupied = Rect.fromLTWH(
              area.center.dx - width / 2,
              area.bottom - height - 8,
              width,
              height,
            );
            const buttonSize = MapCopyrightButton.buttonSize;
            final mapHeight = occupied.top - area.top;
            return Stack(
              children: [
                Positioned.fill(child: _buildMap(context, layout, occupied)),
                if (widget.attribution case final button?
                    when area.width >= buttonSize && mapHeight >= buttonSize)
                  Positioned(
                    left:
                        area.right -
                        buttonSize -
                        math.min(12, (area.width - buttonSize) / 2),
                    top:
                        occupied.top -
                        buttonSize -
                        math.min(12, (mapHeight - buttonSize) / 2),
                    child: PointerInterceptor(child: button),
                  ),
                AnimatedPositioned.fromRect(
                  rect: occupied,
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: PointerInterceptor(
                    child: AchievementRegionCard(
                      key: _cardKey,
                      controller: _controller,
                      worldview: worldview,
                      rankingOpen: showRanking,
                      onToggleRanking: () =>
                          setState(() => _rankingOpen = !_rankingOpen),
                      onRankSelected: (id) {
                        setState(() => _rankingOpen = false);
                        _controller.select(id);
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildMap(BuildContext context, AppLayout layout, Rect occupied) {
    final outline = _controller.outline;
    final map = (
      featureGeojson: outline?.featureGeojson,
      flyToBounds: outline?.bounds,
      flyToView:
          widget.initialCountry != null &&
              _controller.selectedId == null &&
              _controller.initialCameraRevision != _openedCameraRevision
          ? _initialView
          : null,
      boundsPadding: layout.mapFitPaddingForOverlay(occupied),
      cameraRevision:
          _controller.cameraRevision + _controller.initialCameraRevision,
    );
    return widget.mapBuilder(context, map);
  }
}

class _ExplorerLayout extends StatelessWidget {
  const _ExplorerLayout({
    required this.title,
    required this.onBack,
    required this.camera,
    required this.body,
  });

  final String title;
  final VoidCallback onBack;
  final Widget camera;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    // A Scaffold's canvas Material absorbs hits even with a transparent color.
    // Here the map is a sibling below us; only visible chrome should intercept.
    final media = MediaQuery.of(context);
    return Material(
      type: MaterialType.transparency,
      child: AppLayoutBuilder(
        builder: (context, layout) => Stack(
          children: [
            // Reserve the controls' height for camera fits and the list. The
            // retained map is still visible and draggable behind the header.
            Positioned.fill(
              top:
                  layout.headerBounds.top +
                  layout.headerTopInset +
                  CapsuleBarConstants.barContentHeight +
                  CapsuleBarConstants.barBottomInset,
              bottom: media.viewInsets.bottom,
              child: MediaQuery(
                data: media
                    .removePadding(removeTop: true)
                    .removeViewInsets(removeBottom: true),
                child: body,
              ),
            ),
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 2,
              child: CapsuleStyleOverlayAppBar.overlayBar(
                title: title,
                onBack: onBack,
                trailing: camera,
                surfaceStyle: CapsuleBarSurfaceStyle.mapGlass,
                foregroundColor: context.appColors.deepGreen,
                passThroughBackground: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

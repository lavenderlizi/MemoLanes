import 'package:material_ui/material_ui.dart';
import 'package:memolanes/common/component/base_map_webview.dart';
import 'package:memolanes/src/rust/api/api.dart' as api;

typedef AchievementRegionMapState = ({
  String? featureGeojson,
  MapBounds? flyToBounds,
  MapView? flyToView,
  EdgeInsets boundsPadding,
  int cameraRevision,
});

enum SharedMapScene {
  record,
  hidden,
  overview,
  explorer;

  bool get isAchievement => this == overview || this == explorer;
}

/// The shell owns the native view key. Clients publish drawing/camera inputs,
/// never move the platform view into their own layout subtree.
class SharedMapController extends ChangeNotifier {
  final mapKey = GlobalKey<BaseMapWebviewState>();
  final viewportKey = GlobalKey();
  BaseMapWebview? _record;
  AchievementRegionMapState? _explorer;
  SharedMapScene _scene = SharedMapScene.record;
  int _cameraOwner = 0;
  SharedMapScene get scene => _scene;
  set scene(SharedMapScene next) {
    if (_scene == next) return;
    if (_scene.isAchievement || next.isAchievement) {
      _cameraOwner++;
      _explorer = null;
    }
    if (_scene.isAchievement && !next.isAchievement) {
      returnPending = true;
      _achievementRenderer = null;
    }
    _scene = next;
    notifyListeners();
  }

  MapView? overviewView;
  bool fitOverviewGlobe = true;
  bool groundVisible = true;
  bool flightVisible = true;
  int overviewRevision = 0;
  api.MapRendererProxy? _achievementRenderer;
  set achievementRenderer(api.MapRendererProxy? renderer) {
    if (_disposed ||
        !_scene.isAchievement ||
        _achievementRenderer == renderer) {
      return;
    }
    _achievementRenderer = renderer;
    notifyListeners();
  }

  bool overviewMoved = false;
  api.MapRendererProxy? mainRenderer;

  MapView? returnView;
  bool returnPending = false;

  Future<MapView?> readHomeView() async {
    if (returnPending) return returnView;
    final fallback = _record?.initialMapView;
    return await mapKey.currentState?.getCurrentMapView().timeout(
          const Duration(milliseconds: 500),
          onTimeout: () => fallback,
        ) ??
        fallback;
  }

  void publishRecord(BaseMapWebview map) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      _record = map;
      notifyListeners();
    });
  }

  bool _disposed = false;
  void publishExplorer(AchievementRegionMapState map) {
    if (_scene != SharedMapScene.explorer || _explorer == map) return;
    _explorer = map;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class SharedMapHost extends StatelessWidget {
  const SharedMapHost({super.key, required this.controller, this.onRegionTap});
  final SharedMapController controller;
  final ValueChanged<MapCoordinate>? onRegionTap;

  @override
  Widget build(BuildContext context) => SizedBox.expand(
    key: controller.viewportKey,
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final map = controller._record;
        if (map == null) return const SizedBox.expand();
        final scene = controller.scene;
        final explorer = scene == SharedMapScene.explorer;
        final overview = scene == SharedMapScene.overview;
        final achievement = scene.isAchievement;
        final target = controller._explorer;
        return BaseMapWebview(
          key: controller.mapKey,
          mapRendererProxy: achievement
              ? controller._achievementRenderer ??
                    controller.mainRenderer ??
                    map.mapRendererProxy
              : map.mapRendererProxy,
          styleStore: map.styleStore,
          initialMapView: map.initialMapView,
          flyToBounds: achievement
              ? (explorer ? target?.flyToBounds : null)
              : map.flyToBounds,
          flyToView: overview
              ? controller.overviewView
              : explorer
              ? target?.flyToView
              : map.flyToView,
          frameGlobe: overview && controller.fitOverviewGlobe,
          returnMapView: !achievement && controller.returnPending
              ? controller.returnView
              : null,
          onMapReturnCompleted: () => controller.returnPending = false,
          boundsPadding: explorer ? target?.boundsPadding : map.boundsPadding,
          cameraOwner: controller._cameraOwner,
          cameraRevision: overview
              ? controller.overviewRevision
              : explorer
              ? target?.cameraRevision ?? 0
              : null,
          achievementRegionGeoJson: explorer ? target?.featureGeojson : null,
          overlayPanel: achievement ? null : map.overlayPanel,
          trackingMode: scene == SharedMapScene.record
              ? map.trackingMode
              : TrackingMode.off,
          onMapAttributionChanged: map.onMapAttributionChanged,
          onMapTap: scene == SharedMapScene.record && map.onMapTap != null
              ? () {
                  if (controller.scene == SharedMapScene.record) {
                    map.onMapTap?.call();
                  }
                }
              : null,
          onCoordinateTap: explorer ? onRegionTap : null,
          onMapMoved: () {
            if (controller.scene == SharedMapScene.overview) {
              controller.overviewMoved = true;
            }
            if (controller.scene == SharedMapScene.record) {
              controller.returnView = null;
              map.onMapMoved?.call();
            }
          },
          onRoughMapViewUpdate: (view) {
            if (controller.scene == SharedMapScene.record) {
              map.onRoughMapViewUpdate?.call(view);
            }
          },
        );
      },
    ),
  );
}

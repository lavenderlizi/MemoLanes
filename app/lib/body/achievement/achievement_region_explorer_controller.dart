import 'package:flutter/foundation.dart';
import 'package:memolanes/body/achievement/achievement_region_sort.dart';
import 'package:memolanes/body/achievement/shared/achievement_region_rows.dart';
import 'package:memolanes/common/log.dart';
import 'package:memolanes/common/region_preference.dart';
import 'package:memolanes/src/rust/achievement/region.dart' show RegionEntity;
import 'package:memolanes/src/rust/api/achievement.dart' as achievement;

typedef RegionCardLevel = ({
  achievement.GeoEntityId? parent,
  RegionRows rows,
  achievement.GeoEntityId? selected,
});

typedef RegionCardRows = ({RegionRows unlocked, bool hasStats});

class _NavigationFrame {
  const _NavigationFrame({
    required this.parent,
    required this.rows,
    required this.selectedId,
    required this.outline,
    required this.scrollOffset,
    required this.sortMode,
    required this.hasRegionStats,
  });

  final achievement.GeoEntityId? parent;
  final RegionRows rows;
  final achievement.GeoEntityId? selectedId;
  final achievement.RegionGeometry? outline;
  final double scrollOffset;
  final AchievementRegionSort sortMode;
  final bool hasRegionStats;
}

/// List navigation and accepted map state; no map renderer is owned here.
class AchievementRegionExplorerController extends ChangeNotifier {
  AchievementRegionExplorerController({
    required this.worldviewManager,
    Future<RegionRows> Function()? loadRoot,
    Future<RegionRows> Function(achievement.GeoEntityId)? loadChildren,
    this._loadGeometry,
    this._locate = achievement.regionPathAt,
  }) : _loadRoot = loadRoot ?? loadAchievementRegionRows,
       _loadChildren = loadChildren ?? loadAchievementRegionRows {
    _activating = worldviewManager.addActivationListener(_onActivation);
  }

  final WorldviewManager worldviewManager;
  final Future<RegionRows> Function() _loadRoot;
  final Future<RegionRows> Function(achievement.GeoEntityId) _loadChildren;
  final Future<achievement.RegionGeometry?> Function(achievement.GeoEntityId)?
  _loadGeometry;
  final Future<List<achievement.GeoEntityId>> Function({
    required double lng,
    required double lat,
  })
  _locate;
  final List<_NavigationFrame> _frames = [];
  achievement.GeoEntityId? _previewParent;
  Future<RegionCardRows>? _preview;
  int _stageGeneration = 0;
  int _selectionGeneration = 0;
  int _worldviewGeneration = 0;
  late bool _activating;
  bool _disposed = false;
  bool _awaitingInitialRoot = false;
  bool _selectFirstOnOpen = true;
  achievement.GeoEntityId? _preferredRoot;
  bool _selectFirstChild = false;
  int _tapRevision = 0;
  achievement.GeoEntityId? _parent;
  achievement.RegionGeometry? _cachedGeometry;
  Future<void>? _geometryRepair;
  Future<void>? _geometryRead;

  RegionRows rows = const {};
  bool hasRegionStats = false;
  AchievementRegionSort sortMode = AchievementRegionSort.area;
  achievement.GeoEntityId? selectedId;
  achievement.RegionGeometry? outline;
  Object? listError;
  Object? geometryError;
  bool isLoading = false;
  bool isGeometryLoading = false;
  double? restoredScrollOffset;
  int cameraRevision = 0;
  int initialCameraRevision = 0;
  bool get canGoBack => _frames.isNotEmpty;
  achievement.GeoEntityId? get parent => _parent;
  int get depth => _frames.length;
  RegionEntity? get parentEntity => _frames.lastOrNull?.rows[_parent];

  RegionCardLevel cardLevelAt(int level) {
    if (level == depth) {
      return (parent: _parent, rows: rows, selected: selectedId);
    }
    final frame = _frames[level];
    return (parent: frame.parent, rows: frame.rows, selected: frame.selectedId);
  }

  // During a horizontal drag the incoming card and the committed level
  // share the same read, including its largest unlocked subdivision.
  Future<RegionCardRows> previewChildren(achievement.GeoEntityId id) {
    if (_previewParent != id || _preview == null) {
      _previewParent = id;
      _preview = Future.sync(() => _loadChildren(id)).then(_rank);
    }
    return _preview!;
  }

  static RegionCardRows _rank(
    RegionRows result, [
    AchievementRegionSort mode = AchievementRegionSort.area,
  ]) {
    final ranked =
        result.entries
            .where((entry) => entry.value.visitedAreaM2 > BigInt.zero)
            .toList()
          ..sort(
            (a, b) => mode.compare(
              aVisited: a.value.visitedAreaM2.toDouble(),
              aTotal: a.value.totalAreaM2.toDouble(),
              aSortKey: a.value.isoA3Eh ?? a.value.nameKey.value,
              bVisited: b.value.visitedAreaM2.toDouble(),
              bTotal: b.value.totalAreaM2.toDouble(),
              bSortKey: b.value.isoA3Eh ?? b.value.nameKey.value,
            ),
          );
    return (unlocked: Map.fromEntries(ranked), hasStats: result.isNotEmpty);
  }

  void openRoot({
    achievement.GeoEntityId? initialSelection,
    bool selectFirst = true,
  }) {
    _preview = null;
    _selectFirstOnOpen = selectFirst;
    _awaitingInitialRoot = initialSelection != null || selectFirst;
    _preferredRoot = initialSelection;
    _selectFirstChild = false;
    _frames.clear();
    _parent = null;
    rows = const {};
    hasRegionStats = false;
    sortMode = AchievementRegionSort.area;
    restoredScrollOffset = null;
    _clearSelection();
    initialCameraRevision++;
    _loadStage();
    notifyListeners();
  }

  void select(achievement.GeoEntityId id) {
    // The focused parent is not a row in its own subdivisions list.
    if (_activating || (selectedId != id && !rows.containsKey(id))) return;
    _tapRevision++;
    _select(id);
  }

  void showCountryRanking() {
    if (_parent != null || selectedId == null) return;
    _tapRevision++;
    _clearSelection();
    notifyListeners();
  }

  Future<void> selectAt({required double lng, required double lat}) async {
    if (_activating || (rows.isEmpty && _frames.isEmpty)) return;
    final tap = ++_tapRevision;
    final stage = _stageGeneration;
    try {
      final path = await _locate(lng: lng, lat: lat);
      // Loading the default child can finish during lookup. Only a newer
      // choice or a different navigation level supersedes the user's tap.
      if (_disposed || tap != _tapRevision || stage != _stageGeneration) {
        return;
      }
      final hit = path.where(rows.containsKey).firstOrNull;
      if (hit != null) {
        if (hit != selectedId) select(hit);
        return;
      }
      // Within the current parent, only unlocked siblings can be picked.
      // Outside it, enter the tapped country's card at the root level.
      if (_frames.isEmpty || path.contains(_parent)) return;
      final country = path.where(_frames.first.rows.containsKey).firstOrNull;
      if (country != null) _restoreLevel(0, focus: country);
    } catch (error, stack) {
      if (!_disposed) {
        log.error('Looking up tapped achievement region: $error', stack);
      }
    }
  }

  void drillInto(
    achievement.GeoEntityId id,
    double scrollOffset, {
    bool selectFirstChild = false,
  }) {
    if (_activating || rows[id]?.hasChildren != true) return;
    _frames.add(
      _NavigationFrame(
        parent: _parent,
        rows: rows,
        selectedId: selectedId,
        outline: outline,
        scrollOffset: scrollOffset,
        sortMode: sortMode,
        hasRegionStats: hasRegionStats,
      ),
    );
    _parent = id;
    _selectFirstChild = selectFirstChild;
    rows = const {};
    hasRegionStats = false;
    sortMode = AchievementRegionSort.area;
    restoredScrollOffset = null;
    if (!selectFirstChild) _select(id);
    _loadStage();
    if (selectFirstChild) notifyListeners();
  }

  Future<void> openSelectedChildren({bool Function()? stillRequested}) async {
    final id = selectedId;
    if (id == null || rows[id]?.hasChildren != true) return;
    final stage = _stageGeneration;
    final selection = _selectionGeneration;
    // A swipe can land during the parent's fly-in. Save its outline for Back
    // and discard the swipe if the user has since moved on.
    if (isGeometryLoading) await _geometryRead;
    if (_disposed ||
        stage != _stageGeneration ||
        selection != _selectionGeneration ||
        stillRequested?.call() == false) {
      return;
    }
    drillInto(id, 0, selectFirstChild: true);
  }

  /// Returns false at the root so the caller can close the explorer.
  bool back({int? toDepth}) {
    if (_activating || _frames.isEmpty) return false;
    final target = toDepth ?? depth - 1;
    if (target < 0 || target >= depth) return false;
    _restoreLevel(target);
    return true;
  }

  void _restoreLevel(int target, {achievement.GeoEntityId? focus}) {
    final frame = _frames[target];
    _frames.removeRange(target, depth);
    _selectFirstChild = false;
    _stageGeneration++;
    _parent = frame.parent;
    rows = frame.rows;
    hasRegionStats = frame.hasRegionStats;
    sortMode = frame.sortMode;
    listError = null;
    isLoading = false;
    restoredScrollOffset = frame.scrollOffset;
    _clearSelection();
    selectedId = focus ?? frame.selectedId;
    final saved = frame.outline;
    if (selectedId == null) {
      initialCameraRevision++;
    } else if (saved != null &&
        saved.entityId == selectedId &&
        saved.worldview == worldviewManager.currentWorldview) {
      outline = saved;
      _cachedGeometry = saved;
      cameraRevision++;
    } else {
      _readGeometry(selectedId!);
    }
    notifyListeners();
  }

  void changeSort(AchievementRegionSort mode) {
    if (_activating || sortMode == mode) return;
    sortMode = mode;
    rows = _rank(rows, mode).unlocked;
    notifyListeners();
  }

  void _clearSelection() {
    _selectionGeneration++;
    selectedId = null;
    outline = null;
    _cachedGeometry = null;
    geometryError = null;
    isGeometryLoading = false;
  }

  void _select(achievement.GeoEntityId id) {
    if (selectedId == id && _cachedGeometry != null) {
      outline = _cachedGeometry;
      cameraRevision++;
      notifyListeners();
      return;
    }
    _clearSelection();
    selectedId = id;
    _readGeometry(id);
    notifyListeners();
  }

  void retrySelectedGeometry() {
    final id = selectedId;
    if (_activating || id == null || geometryError == null) return;
    _tapRevision++;
    _readGeometry(id, repair: true);
    notifyListeners();
  }

  Future<void> _repairGeometry() async {
    final pending = _geometryRepair ??= worldviewManager.repairGeoData(
      worldviewManager.currentWorldview,
    );
    try {
      await pending;
    } finally {
      if (identical(_geometryRepair, pending)) _geometryRepair = null;
    }
  }

  void _readGeometry(achievement.GeoEntityId id, {bool repair = false}) {
    final selection = ++_selectionGeneration;
    final worldview = _worldviewGeneration;
    isGeometryLoading = true;
    geometryError = null;
    bool isCurrent() =>
        !_disposed &&
        !_activating &&
        worldview == _worldviewGeneration &&
        selection == _selectionGeneration &&
        selectedId == id;
    _geometryRead =
        Future.sync(() async {
          if (repair) {
            await _repairGeometry();
          } else if (_geometryRepair case final pending?) {
            await pending;
          }
          if (!isCurrent()) return null;
          return _loadGeometry?.call(id) ??
              achievement.regionGeometry(entityId: id);
        }).then(
          (result) {
            if (!isCurrent()) return;
            isGeometryLoading = false;
            if (result != null &&
                result.entityId == id &&
                result.worldview == worldviewManager.currentWorldview) {
              outline = result;
              _cachedGeometry = result;
              cameraRevision++;
            } else {
              outline = null;
            }
            notifyListeners();
          },
          onError: (Object error) {
            if (!isCurrent()) return;
            isGeometryLoading = false;
            geometryError = error;
            notifyListeners();
          },
        );
  }

  void _loadStage() {
    final stage = ++_stageGeneration;
    final worldview = _worldviewGeneration;
    listError = null;
    isLoading = !_activating;
    if (_activating) return;
    final parent = _parent;
    final data = parent != null && _selectFirstChild
        ? previewChildren(parent)
        : Future.sync(
            () => parent == null ? _loadRoot() : _loadChildren(parent),
          ).then(_rank);
    data.then(
      (result) {
        if (_disposed ||
            _activating ||
            stage != _stageGeneration ||
            worldview != _worldviewGeneration) {
          return;
        }
        hasRegionStats = result.hasStats;
        rows = sortMode == AchievementRegionSort.area
            ? result.unlocked
            : _rank(result.unlocked, sortMode).unlocked;
        isLoading = false;
        if (parent == null && _awaitingInitialRoot || _selectFirstChild) {
          final preferred = parent == null ? _preferredRoot : null;
          _awaitingInitialRoot = false;
          _selectFirstChild = false;
          if (rows.isNotEmpty) {
            _select(
              preferred != null && rows.containsKey(preferred)
                  ? preferred
                  : rows.keys.first,
            );
            return;
          }
        }
        notifyListeners();
      },
      onError: (Object error) {
        if (_disposed ||
            _activating ||
            stage != _stageGeneration ||
            worldview != _worldviewGeneration) {
          return;
        }
        isLoading = false;
        listError = error;
        notifyListeners();
      },
    );
  }

  void retryList() {
    if (_activating) return;
    _preview = null;
    _loadStage();
    notifyListeners();
  }

  void _onActivation(bool activating) {
    if (_disposed) return;
    _worldviewGeneration++;
    _stageGeneration++;
    _activating = activating;
    if (activating) {
      _frames.clear();
      _parent = null;
      rows = const {};
      hasRegionStats = false;
      sortMode = AchievementRegionSort.area;
      listError = null;
      isLoading = false;
      restoredScrollOffset = null;
      _clearSelection();
      initialCameraRevision++;
      notifyListeners();
    } else {
      openRoot(selectFirst: _selectFirstOnOpen);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    worldviewManager.removeActivationListener(_onActivation);
    super.dispose();
  }
}

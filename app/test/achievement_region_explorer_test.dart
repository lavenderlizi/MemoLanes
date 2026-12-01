import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:memolanes/common/duo_device.dart';
import 'package:memolanes/body/achievement/achievement_explorer_map_controls.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:memolanes/common/component/map_controls/screenshot_button.dart';
import 'package:memolanes/common/component/base_map_webview.dart'
    show BaseMapWebviewState, MapBounds;
import 'package:memolanes/body/map/screenshot/screenshot_preview_page.dart';
import 'package:memolanes/body/map/screenshot/screenshot_composition.dart';
import 'package:memolanes/body/achievement/achievement_region_area_list_page.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:memolanes/common/component/map_glass_back_button.dart';
import 'package:memolanes/common/component/capsule_style_overlay_app_bar.dart';
import 'package:memolanes/body/map/overlay/map_picker_card.dart';
import 'package:memolanes/body/time_machine/time_machine_glass_surface.dart';
import 'package:memolanes/theme/app_colors.dart';
import 'package:memolanes/common/component/map_controls/map_copyright_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:memolanes/body/achievement/achievement_region_explorer.dart';
import 'package:memolanes/body/achievement/achievement_region_explorer_controller.dart';
import 'package:memolanes/body/achievement/cards/achievement_countries_card.dart';
import 'package:memolanes/body/achievement/cards/achievement_region_card.dart';
import 'package:memolanes/body/achievement/achievement_body.dart';
import 'package:memolanes/common/achievement_stats_store.dart';
import 'package:memolanes/common/app_haptics.dart';
import 'package:memolanes/common/component/shared_map_host.dart';
import 'package:memolanes/common/gps_manager.dart';
import 'package:memolanes/src/rust/achievement/layer.dart';
import 'package:provider/provider.dart';
import 'package:memolanes/body/achievement/shared/achievement_common.dart';
import 'package:memolanes/body/achievement/shared/achievement_region_rows.dart';
import 'package:memolanes/common/component/app_navigation_shell.dart';
import 'package:memolanes/common/app_translation_loader.dart';
import 'package:memolanes/src/rust/achievement/region.dart';
import 'package:memolanes/src/rust/api/achievement.dart';
import 'package:memolanes/src/rust/api/api.dart'
    show LayerFilter, MapRendererProxy;
import 'package:memolanes/src/rust/frb_generated.dart';
import 'package:memolanes/theme/app_theme.dart';

import 'support/achievement_region_fixtures.dart';
import 'support/duo_hardware_test_data.dart';

const _a = GeoEntityId(field0: 1);
const _b = GeoEntityId(field0: 2);
const _leaf = GeoEntityId(field0: 3);
const _otherSubdivision = GeoEntityId(field0: 4);
const _enUs = Locale('en', 'US');

RegionEntity _row(
  String name,
  int area, {
  bool children = false,
  int? total,
  String? flagCode,
}) => regionRow(
  name,
  children: children,
  area: area * 1000000,
  total: (total ?? area * 2) * 1000000,
  iso: flagCode,
);

const _map = ValueKey('test region map');
const _bounds = regionBounds;
const _polygon = regionPolygon;

class _WorldviewApi implements RustLibApi {
  final layers = <AchievementLayer?>[];

  @override
  Future<MapRendererProxy> crateApiAchievementAchievementMapRenderer({
    AchievementLayer? layer,
  }) async {
    layers.add(layer);
    return _Renderer();
  }

  @override
  String crateApiAchievementWorldviewId({required Worldview that}) => that.name;

  @override
  LayerFilter crateApiApiGetCurrentMainMapLayerFilter() =>
      LayerFilter(currentJourney: true, defaultKind: true, flightKind: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Renderer extends Fake implements MapRendererProxy {}

class _TestWakelock extends WakelockPlusMacOSPlugin {
  @override
  Future<void> toggle({required bool enable}) async {}
}

class _CaptureMap extends BaseMapWebviewState {
  final captures = <bool>[];
  @override
  Future<({Uint8List png, Size logicalSize})> captureScreenshot({
    bool globePair = false,
  }) async {
    captures.add(globePair);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(360, 640);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      return (
        png: data.buffer.asUint8List(),
        logicalSize: const Size(360, 640),
      );
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}

class _Gps extends ChangeNotifier implements GpsManager {
  @override
  GpsRecordingStatus get recordingStatus => GpsRecordingStatus.none;
  @override
  Stream<void> get journeyFinalized => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Stats extends AchievementStatsStore {
  @override
  AchievementAreaStats get stats =>
      const AchievementAreaStats(totalKm2: 6, groundKm2: 2, flightKm2: 4);
  @override
  Future<void> refresh() async {}
}

class _Fixture {
  _Fixture({this.failOnce = false, this.missingChinaOutline = false});

  final bool failOnce;
  final bool missingChinaOutline;
  int geometryAttempts = 0;
  int attributionReads = 0;
  final geometryAttemptsById = <GeoEntityId, int>{};
  final manager = regionWorldviewManager();

  AchievementRegionMapState? mapState;

  AchievementRegionExplorer page({
    bool chrome = false,
    RegionRows? rootRows,
    Map<GeoEntityId, RegionRows> childRows = const {},
    bool longList = false,
    bool differingSort = false,
    bool? rawChildren,
    GeoEntityId? initialCountry,
    Future<void>? parentGeometryReady,
    BaseMapWebviewState? map,
    VoidCallback? onClose,
    Key? key,
  }) => AchievementRegionExplorer(
    key: key,
    initialCountry: initialCountry,
    readMap: () => map,
    onClose: onClose ?? () {},
    createController: () => AchievementRegionExplorerController(
      worldviewManager: manager,
      loadRoot: () async =>
          rootRows ??
          {
            if (longList)
              for (var i = 10; i < 30; i++)
                GeoEntityId(field0: i): _row('Region $i', i),
            _a: _row('Canada', 3, total: differingSort ? 12 : null),
            _b: _row(
              'country.CHN',
              2,
              children: true,
              total: differingSort ? 2 : null,
            ),
          },
      loadChildren: (id) async =>
          childRows[id] ??
          {
            if (rawChildren != false)
              _leaf: _row(
                'Test subdivision',
                rawChildren == true ? 0 : 1,
                total: 10,
              ),
            if (differingSort)
              _otherSubdivision: _row('Other subdivision', 2, total: 40),
          },
      loadGeometry: (id) async {
        if (id == _b && parentGeometryReady != null) await parentGeometryReady;
        if (id == _b && missingChinaOutline) {
          return null;
        }
        geometryAttempts++;
        final attempt = geometryAttemptsById.update(
          id,
          (n) => n + 1,
          ifAbsent: () => 1,
        );
        if (failOnce && id == _a && attempt == 1) {
          throw StateError('test');
        }
        return regionGeometryFixture(id);
      },
      locate: ({required lng, required lat}) async =>
          lng < 0 ? [_a] : [_leaf, _b],
    ),
    controlsBuilder: chrome
        ? (context, region) => AchievementExplorerMapControls(
            region: region,
            showLayers: false,
            readAttribution: () async {
              attributionReads++;
              return null;
            },
          )
        : null,
    mapBuilder: (context, state) {
      mapState = state;
      // In the shell the Explorer only publishes the map viewport.
      if (onClose != null) return const SizedBox.expand(key: _map);
      return Stack(
        key: _map,
        fit: StackFit.expand,
        children: [const ColoredBox(color: Colors.blue)],
      );
    },
  );
}

Future<void> _pumpApp(
  WidgetTester tester,
  Widget home, {
  double scale = 1,
  EdgeInsets padding = EdgeInsets.zero,
  double keyboardInset = 0,
  Locale locale = _enUs,
}) async {
  const loader = AppTranslationLoader();
  await tester.runAsync(() async {
    await loader.load('assets/translations', locale);
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: [locale],
        startLocale: locale,
        path: 'assets/translations',
        assetLoader: loader,
        saveLocale: false,
        child: Builder(
          builder: (context) => MaterialApp(
            theme: AppTheme.light,
            localizationsDelegates: [
              ...GlobalMaterialLocalizations.delegates,
              ...context.localizationDelegates,
            ],
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            builder: (context, child) => MediaQuery.withClampedTextScaling(
              minScaleFactor: scale,
              maxScaleFactor: scale,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding: padding,
                  viewPadding: padding,
                  viewInsets: EdgeInsets.only(bottom: keyboardInset),
                ),
                child: child!,
              ),
            ),
            home: home,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  });
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = _WorldviewApi();
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/shared_preferences'),
          (call) async => call.method == 'getAll' ? <String, Object>{} : null,
        );
    await EasyLocalization.ensureInitialized();
    RustLib.initMock(api: api);
  });
  tearDownAll(RustLib.dispose);
  setUp(() {
    final previous = AppHaptics.debugHapticsEnabledOverride;
    AppHaptics.debugHapticsEnabledOverride = false;
    addTearDown(() => AppHaptics.debugHapticsEnabledOverride = previous);
  });

  testWidgets(
    'globe layers toggle independently and region back restores the expanded achievements',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final shared = SharedMapController();
      addTearDown(shared.dispose);
      final fixture = _Fixture();
      await fixture.manager.initialize();
      final explorer = ValueNotifier<Widget?>(null);
      addTearDown(explorer.dispose);
      void openRegions([GeoEntityId? country]) {
        explorer.value = fixture.page(
          initialCountry: country,
          childRows: {
            _b: {_leaf: _row('Zhejiang', 2, children: true)},
            _leaf: {_otherSubdivision: _row('Lishui', 1)},
          },
          onClose: () => explorer.value = null,
        );
      }

      var mapTaps = 0;
      await _pumpApp(
        tester,
        MultiProvider(
          providers: [
            ChangeNotifierProvider<GpsManager>(create: (_) => _Gps()),
            ChangeNotifierProvider<AchievementStatsStore>(
              create: (_) => _Stats(),
            ),
          ],
          child: ValueListenableBuilder<Widget?>(
            valueListenable: explorer,
            builder: (_, overlay, _) => AppNavigationShell(
              fullBleedOverlay: overlay,
              retainedMap: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => mapTaps++,
              ),
              navigationVisible: false,
              navigationBuilder: (_, {required axis}) => const SizedBox(),
              bodyBuilder: ({required topSafeArea, required bottomSafeArea}) =>
                  AchievementBody(
                    sharedMap: shared,
                    onOpenCountry: openRegions,
                    onOpenExplorer: openRegions,
                  ),
            ),
          ),
        ),
      );
      final ground = find.text('Ground explored area'),
          flight = find.text('Flight explored area');
      expect(
        tester.getCenter(ground).dx,
        lessThan(tester.getCenter(flight).dx),
      );
      expect(
        find.ancestor(
          of: ground,
          matching: find.byType(TimeMachineGlassSurface),
        ),
        findsOneWidget,
      );
      expect(find.byType(AchievementCountriesHeader), findsNothing);
      await tester.tapAt(const Offset(180, 380));
      expect(mapTaps, 1);
      for (final card in [ground, flight, ground]) {
        await tester.tap(card);
        await tester.pumpAndSettle();
      }
      expect(api.layers, [
        AchievementLayer.all,
        AchievementLayer.flight,
        null,
        AchievementLayer.default_,
      ]);
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(find.byType(AchievementCountriesHeader), findsOneWidget);
      expect(ground.hitTestable(), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(AchievementCountriesHeader),
          matching: find.byType(MapPickerCard),
        ),
        findsOneWidget,
      );
      final expandedPanel = tester.element(find.byType(MapPickerCard));
      final countries = tester.widget<AchievementCountriesCard>(
        find.byType(AchievementCountriesCard),
      );
      final card = find.byType(AchievementRegionCard);
      for (final (depth, name) in ['China', 'Zhejiang', 'Lishui'].indexed) {
        countries.onOpenCountry(_b);
        await tester.pumpAndSettle();
        for (var i = 0; i < depth; i++) {
          await tester.drag(card, const Offset(-180, 0));
          await tester.pumpAndSettle();
        }
        expect(
          find.descendant(of: card, matching: find.text(name)),
          findsOneWidget,
        );
        await tester.tap(find.byType(MapGlassBackButton));
        await tester.pumpAndSettle();
        expect(tester.element(find.byType(MapPickerCard)), same(expandedPanel));
        expect(find.text('Show less').hitTestable(), findsOneWidget);
      }
      countries.onOpenExplorer();
      await tester.pumpAndSettle();
      await tester.tap(find.text('China'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show region ranking'));
      await tester.pumpAndSettle();
      expect(find.byType(AchievementRegionSortControl), findsOneWidget);
      await tester.tap(find.byType(MapGlassBackButton));
      await tester.pumpAndSettle();
      expect(tester.element(find.byType(MapPickerCard)), same(expandedPanel));
      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();
      expect(find.byType(AchievementCountriesHeader), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a flag opens its own card, with scoped swipes and map picks', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fixture = _Fixture();
    await fixture.manager.initialize();
    final key = GlobalKey<AchievementRegionExplorerState>();
    await _pumpApp(
      tester,
      fixture.page(key: key, initialCountry: _b, differingSort: true),
    );
    final card = find.byType(AchievementRegionCard);
    Finder title(String name) =>
        find.descendant(of: card, matching: find.text(name));
    expect(title('China'), findsOneWidget);
    expect(title('Total area'), findsOneWidget);
    final heading = find.descendant(
      of: find.byType(CapsuleStyleOverlayAppBar),
      matching: find.text('Countries & Regions'),
    );
    expect(
      tester.widget<Text>(heading).style!.color,
      tester.element(heading).appColors.deepGreen,
    );
    expect(find.byType(MapGlassBackButton), findsOneWidget);
    expect(fixture.mapState!.panBounds, isNull);
    final initialRevision = fixture.mapState!.cameraRevision;
    final initialY = tester.getTopLeft(title('China')).dy;
    // A short drag reveals a neighbor but snaps back to the same country.
    await tester.drag(card, const Offset(0, 50));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title('China')).dy, closeTo(initialY, .1));
    expect(fixture.mapState!.cameraRevision, initialRevision);
    final vertical = await tester.startGesture(tester.getCenter(card));
    await vertical.moveBy(const Offset(0, 30));
    await tester.pump();
    await vertical.moveBy(const Offset(0, 45));
    await tester.pump();
    expect(tester.getTopLeft(title('China')).dy, greaterThan(initialY + 35));
    expect(tester.getTopLeft(title('Canada')).dy, lessThan(initialY));
    expect(fixture.mapState!.cameraRevision, initialRevision);
    await vertical.moveBy(const Offset(0, 65));
    await vertical.up();
    await tester.pumpAndSettle();
    expect(title('Canada'), findsOneWidget);
    key.currentState!.selectAt((lng: 120, lat: 30));
    await tester.pumpAndSettle();
    expect(title('China'), findsOneWidget);
    final horizontal = await tester.startGesture(tester.getCenter(card));
    final initialX = tester.getTopLeft(title('China')).dx;
    await horizontal.moveBy(const Offset(-30, 0));
    await tester.pump();
    await horizontal.moveBy(const Offset(-100, 0));
    await tester.pump();
    await tester.pump();
    expect(tester.getTopLeft(title('China')).dx, lessThan(initialX - 80));
    expect(
      tester.getTopLeft(title('Other subdivision')).dx,
      greaterThan(initialX),
    );
    expect(fixture.mapState!.panBounds, isNull);
    await horizontal.moveBy(const Offset(-120, 0));
    await horizontal.up();
    await tester.pumpAndSettle();
    expect(title('Other subdivision'), findsOneWidget);
    expect(fixture.mapState!.panBounds, isNull);
    key.currentState!.selectAt((lng: -100, lat: 50));
    await tester.pumpAndSettle();
    expect(title('Canada'), findsOneWidget);
    key.currentState!.selectAt((lng: 120, lat: 30));
    await tester.pumpAndSettle();
    expect(title('China'), findsOneWidget);
    await tester.drag(card, const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(title('Other subdivision'), findsOneWidget);
    key.currentState!.selectAt((lng: 120, lat: 30));
    await tester.pumpAndSettle();
    expect(title('Test subdivision'), findsOneWidget);
    await tester.drag(card, const Offset(250, 0));
    await tester.pumpAndSettle();
    expect(title('China'), findsOneWidget);
    expect(fixture.mapState!.panBounds, isNull);
    expect(
      find.descendant(
        of: card,
        matching: find.byIcon(Icons.chevron_right_rounded),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: card,
        matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
      ),
      findsNothing,
    );
    await tester.tap(find.byTooltip('Show region ranking'));
    await tester.pumpAndSettle();
    final tiles = find.byType(AchievementRegionAreaListTile);
    expect(
      tester
          .widgetList<AchievementRegionAreaListTile>(tiles)
          .map((row) => (row.rank, row.item.name, row.item.selected)),
      [(1, 'Canada', false), (2, 'China', true)],
    );
    await tester.tap(find.descendant(of: tiles, matching: find.text('Canada')));
    await tester.pumpAndSettle();
    expect(tiles, findsNothing);
    expect(title('Canada'), findsOneWidget);
    key.currentState!.selectAt((lng: 120, lat: 30));
    await tester.pumpAndSettle();
    await tester.drag(card, const Offset(-110, 0));
    await tester.pumpAndSettle();
    expect(title('Other subdivision'), findsOneWidget);
  });

  testWidgets(
    'Chinese cards enter a subdivision by swiping left and return by swiping right',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = _Fixture();
      await fixture.manager.initialize();
      await _pumpApp(
        tester,
        fixture.page(initialCountry: _b),
        locale: const Locale('zh', 'CN'),
      );
      final card = find.byType(AchievementRegionCard);
      Finder title(String name) =>
          find.descendant(of: card, matching: find.text(name));
      await tester.drag(card, const Offset(130, 0));
      await tester.pumpAndSettle();
      expect(title('中国'), findsOneWidget);
      await tester.drag(card, const Offset(-105, 0));
      await tester.pumpAndSettle();
      expect(title('Test subdivision'), findsOneWidget);
      await tester.drag(card, const Offset(105, 0));
      await tester.pumpAndSettle();
      expect(title('中国'), findsOneWidget);
      // Short flicks use release velocity in the same physical direction.
      await tester.fling(card, const Offset(-60, 0), 900);
      await tester.pumpAndSettle();
      expect(title('Test subdivision'), findsOneWidget);
      await tester.fling(card, const Offset(60, 0), 900);
      await tester.pumpAndSettle();
      expect(title('中国'), findsOneWidget);
      expect(find.byTooltip('展开地区排名'), findsOneWidget);
    },
  );

  testWidgets('card swipes tick once per selected page like the time ruler', (
    tester,
  ) async {
    final originalPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = originalPlatform);
    AppHaptics.debugHapticsEnabledOverride = true;
    const channel = MethodChannel('haptic_feedback');
    final messenger = tester.binding.defaultBinaryMessenger;
    final feedback = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      feedback.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final fixture = _Fixture();
    await fixture.manager.initialize();
    final key = GlobalKey<AchievementRegionExplorerState>();
    await _pumpApp(tester, fixture.page(key: key, initialCountry: _b));
    final card = find.byType(AchievementRegionCard);
    await tester.drag(card, const Offset(0, 40));
    await tester.pumpAndSettle();
    expect(feedback, isEmpty);

    final swipe = await tester.startGesture(tester.getCenter(card));
    await swipe.moveBy(const Offset(0, 30));
    await tester.pump();
    await swipe.moveBy(const Offset(0, 90));
    await tester.pump();
    expect(feedback, hasLength(1));
    await swipe.up();
    await tester.pumpAndSettle();
    expect(find.text('Canada'), findsOneWidget);
    key.currentState!.selectAt((lng: 120, lat: 30));
    await tester.pumpAndSettle();
    expect(find.text('China'), findsOneWidget);
    expect(feedback, hasLength(1));

    await tester.drag(card, const Offset(-105, 0));
    await tester.pumpAndSettle();
    expect(find.text('Test subdivision'), findsOneWidget);
    expect(feedback, hasLength(2));
    await tester.drag(card, const Offset(250, 0));
    await tester.pumpAndSettle();
    expect(feedback, hasLength(3));
    for (final call in feedback) {
      expect(call.method, 'selection');
      expect(call.arguments, {
        'useAndroidHapticConstants': true,
        'usage': 'touch',
      });
    }
    AppHaptics.debugHapticsEnabledOverride = false;
    await tester.drag(card, const Offset(0, 140));
    await tester.pumpAndSettle();
    expect(find.text('Canada'), findsOneWidget);
    expect(feedback, hasLength(3));
  });

  testWidgets(
    'a map tap from Lishui focuses the United States and opens its own subdivisions',
    (tester) async {
      const china = _b, us = _a, zhejiang = _leaf;
      const lishui = GeoEntityId(field0: 5),
          california = GeoEntityId(field0: 6);
      const usBounds = MapBounds(west: -125, south: 25, east: -66, north: 49);
      final children = {
        china: {zhejiang: _row('浙江省', 4, children: true)},
        zhejiang: {lishui: _row('丽水市', 2)},
        us: {california: _row('加利福尼亚州', 3)},
      };
      final manager = regionWorldviewManager();
      await manager.initialize();
      final key = GlobalKey<AchievementRegionExplorerState>();
      final targets = <AchievementRegionMapState>[];
      await _pumpApp(
        tester,
        AchievementRegionExplorer(
          key: key,
          initialCountry: china,
          readMap: () => null,
          onClose: () {},
          createController: () => AchievementRegionExplorerController(
            worldviewManager: manager,
            loadRoot: () async => {
              china: _row('country.CHN', 4, children: true),
              us: _row('country.USA', 3, children: true),
            },
            loadChildren: (id) async => children[id]!,
            locate: ({required lng, required lat}) async => [california, us],
            loadGeometry: (id) async => id == us
                ? const RegionGeometry(
                    entityId: us,
                    worldview: Worldview.iso,
                    bounds: usBounds,
                    featureGeojson: _polygon,
                  )
                : regionGeometryFixture(id),
          ),
          mapBuilder: (context, state) {
            targets.add(state);
            return GestureDetector(
              key: _map,
              behavior: HitTestBehavior.opaque,
              onTap: () => key.currentState!.selectAt((lng: -121, lat: 38)),
            );
          },
        ),
        locale: const Locale('zh', 'CN'),
      );
      final card = find.byType(AchievementRegionCard);
      for (final name in ['浙江省', '丽水市']) {
        await tester.drag(card, const Offset(-180, 0));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: card, matching: find.text(name)),
          findsOneWidget,
        );
        expect(targets.last.panBounds, isNull);
      }
      final beforeTap = targets.last.cameraRevision;
      await tester.tapAt(
        tester.getTopLeft(find.byKey(_map)) + const Offset(60, 40),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: card, matching: find.text('美国')),
        findsOneWidget,
      );
      final fits = targets.where((t) => t.cameraRevision > beforeTap);
      expect(fits, isNotEmpty);
      expect(fits.map((t) => t.flyToBounds), everyElement(usBounds));
      expect(targets.last.cameraRevision, beforeTap + 1);
      await tester.drag(card, const Offset(-180, 0));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: card, matching: find.text('加利福尼亚州')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'scrolling a long country ranking preserves the map until a row is picked',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = _Fixture();
      await fixture.manager.initialize();
      await _pumpApp(tester, fixture.page(initialCountry: _a, longList: true));
      final revision = fixture.mapState!.cameraRevision;
      await tester.tap(find.byTooltip('Show region ranking'));
      await tester.pumpAndSettle();
      final ranking = find.descendant(
        of: find.byType(AchievementRegionCard),
        matching: find.byType(ListView),
      );
      final target = find.descendant(
        of: ranking,
        matching: find.text('Region 14'),
      );
      await tester.scrollUntilVisible(
        target,
        180,
        scrollable: find.descendant(
          of: ranking,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(fixture.mapState!.cameraRevision, revision);
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(ranking, findsNothing);
      expect(find.text('Region 14'), findsOneWidget);
      expect(fixture.mapState!.cameraRevision, greaterThan(revision));
      await tester.tap(find.byTooltip('Show region ranking'));
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'region camera captures the current map and independently toggles unlock info and watermark',
    (tester) async {
      final originalWakelock = wakelockPlusPlatformInstance;
      wakelockPlusPlatformInstance = _TestWakelock();
      addTearDown(() => wakelockPlusPlatformInstance = originalWakelock);
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final map = _CaptureMap();
      final fixture = _Fixture();
      await fixture.manager.initialize();
      await _pumpApp(
        tester,
        fixture.page(initialCountry: _b, map: map),
        locale: const Locale('zh', 'CN'),
      );
      await tester.drag(
        find.byType(AchievementRegionCard),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      final camera = find.byType(MapScreenshotButton);
      expect(tester.getCenter(camera).dx, greaterThan(300));
      final composition = find.byType(ScreenshotComposition);
      final logo = find.descendant(
        of: composition,
        matching: find.byType(CustomPaint),
      );
      Future<void> waitForFrame(bool Function() ready) async {
        await tester.runAsync(() async {
          final deadline = DateTime.now().add(const Duration(seconds: 10));
          while (!ready()) {
            if (DateTime.now().isAfter(deadline)) {
              fail('Screenshot transition did not finish');
            }
            await tester.pump(const Duration(milliseconds: 50));
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
      }

      await tester.tap(camera);
      await waitForFrame(() => logo.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(map.captures, [false]);
      expect(
        tester
            .widget<ScreenshotPreviewPage>(find.byType(ScreenshotPreviewPage))
            .logicalSize,
        const Size(360, 640),
      );
      Finder caption(String text) =>
          find.descendant(of: composition, matching: find.text(text));
      final name = caption('Test subdivision');
      expect(name, findsOneWidget);
      expect(caption('已探索面积  1.00 km²'), findsOneWidget);
      expect(caption('总面积  10.00 km²'), findsOneWidget);
      expect(caption('解锁率  10.000%'), findsOneWidget);
      final option = find.widgetWithText(FilterChip, '解锁信息');
      await tester.tap(option);
      await tester.pump();
      expect(name, findsNothing);
      expect(logo, findsOneWidget);
      await tester.tap(find.text('不显示'));
      await tester.pumpAndSettle();
      expect(logo, findsNothing);
      await tester.tap(option);
      await tester.pump();
      expect(name, findsOneWidget);
      expect(logo, findsNothing);
      Navigator.of(tester.element(composition)).pop();
      await waitForFrame(
        () =>
            composition.evaluate().isEmpty &&
            camera.evaluate().isNotEmpty &&
            !tester.widget<MapScreenshotButton>(camera).busy,
      );
      await tester.pumpAndSettle();
      expect(find.text('Test subdivision'), findsOneWidget);
      expect(fixture.mapState!.panBounds, isNull);
    },
  );

  testWidgets(
    'system back cancels a horizontal preview while country geometry loads',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = _Fixture();
      await fixture.manager.initialize();
      final ready = Completer<void>();
      final key = GlobalKey<AchievementRegionExplorerState>();
      var closed = false;
      await _pumpApp(
        tester,
        fixture.page(
          key: key,
          initialCountry: _b,
          parentGeometryReady: ready.future,
          onClose: () => closed = true,
        ),
      );
      final card = find.byType(AchievementRegionCard);
      Finder title(String name) =>
          find.descendant(of: card, matching: find.text(name));
      await tester.drag(card, const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(title('Test subdivision'), findsOneWidget);
      expect(fixture.mapState!.panBounds, isNull);
      key.currentState!.requestBack();
      await tester.pumpAndSettle();
      ready.complete();
      await tester.pumpAndSettle();
      expect(closed, isFalse);
      expect(title('China'), findsOneWidget);
      expect(fixture.mapState!.panBounds, isNull);
    },
  );

  testWidgets(
    'View all ranks countries over the current map until a country is chosen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final fixture = _Fixture();
      await fixture.manager.initialize();
      var open = false;
      await _pumpApp(
        tester,
        StatefulBuilder(
          builder: (context, setState) => open
              ? fixture.page(
                  differingSort: true,
                  onClose: () => setState(() => open = false),
                )
              : Scaffold(
                  body: AchievementCountriesHeader(
                    count: 2,
                    hasCountries: true,
                    onOpenExplorer: () => setState(() => open = true),
                  ),
                ),
        ),
        locale: const Locale('zh', 'CN'),
      );
      await tester.tap(find.text('查看全部'));
      await tester.pumpAndSettle();

      final card = find.byType(AchievementRegionCard);
      final map = tester.element(find.byKey(_map));
      final tiles = find.byType(AchievementRegionAreaListTile);
      List<String> names() => tester
          .widgetList<AchievementRegionAreaListTile>(tiles)
          .map((tile) => tile.item.name)
          .toList();
      expect(Navigator.canPop(tester.element(card)), isFalse);
      expect(find.byType(DraggableScrollableSheet), findsNothing);
      expect(names(), ['Canada', '中国']);
      expect(fixture.geometryAttempts, 0);
      expect(fixture.mapState!.flyToBounds, isNull);
      expect(fixture.mapState!.flyToView, isNull);
      expect(fixture.mapState!.featureGeojson, isNull);
      final revision = fixture.mapState!.cameraRevision;
      final sort = find.byType(AchievementRegionSortControl);
      expect(
        tester.getBottomLeft(sort).dy,
        lessThanOrEqualTo(tester.getTopLeft(tiles.first).dy),
      );
      await tester.tap(find.text('解锁率'));
      await tester.pumpAndSettle();
      expect(names(), ['中国', 'Canada']);
      expect(fixture.geometryAttempts, 0);
      expect(fixture.mapState!.cameraRevision, revision);
      await tester.tap(find.text('探索面积'));
      await tester.pumpAndSettle();
      expect(names(), ['Canada', '中国']);

      await tester.tap(find.text('中国'));
      await tester.pumpAndSettle();
      expect(tiles, findsNothing);
      expect(
        find.descendant(of: card, matching: find.text('中国')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('总面积')),
        findsOneWidget,
      );
      expect(fixture.mapState!.flyToBounds, _bounds);
      expect(fixture.mapState!.featureGeojson, _polygon);
      expect(fixture.geometryAttemptsById.keys, [_b]);
      expect(fixture.mapState!.cameraRevision, greaterThan(revision));
      expect(tester.element(find.byKey(_map)), same(map));
      await tester.tap(find.byType(MapGlassBackButton));
      await tester.pumpAndSettle();
      expect(find.byType(AchievementRegionExplorer), findsNothing);
      expect(find.text('查看全部'), findsOneWidget);
    },
  );

  testWidgets('map picks open a country and each level keeps its ranking', (
    tester,
  ) async {
    final fixture = _Fixture();
    await fixture.manager.initialize();
    final key = GlobalKey<AchievementRegionExplorerState>();
    await _pumpApp(tester, fixture.page(key: key, differingSort: true));
    final card = find.byType(AchievementRegionCard);
    final sort = find.byType(AchievementRegionSortControl);
    final tiles = find.byType(AchievementRegionAreaListTile);
    Finder sortBy(String label) =>
        find.descendant(of: sort, matching: find.text(label));
    List<String> names() => tester
        .widgetList<AchievementRegionAreaListTile>(tiles)
        .map((tile) => tile.item.name)
        .toList();
    await tester.tap(sortBy('Unlock rate'));
    await tester.pumpAndSettle();
    key.currentState!.selectAt((lng: 120, lat: 30));
    await tester.pumpAndSettle();
    expect(tiles, findsNothing);
    expect(find.text('China'), findsOneWidget);
    await tester.tap(find.byTooltip('Show region ranking'));
    await tester.pumpAndSettle();
    final revision = fixture.mapState!.cameraRevision;
    expect(names(), ['China', 'Canada']);
    await tester.tap(sortBy('Explored area'));
    await tester.pumpAndSettle();
    expect(names(), ['Canada', 'China']);
    expect(
      tester.widget<AchievementRegionAreaListTile>(tiles.last).item.selected,
      isTrue,
    );
    expect(fixture.mapState!.cameraRevision, revision);
    await tester.tap(sortBy('Unlock rate'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hide ranking'));
    await tester.pumpAndSettle();
    await tester.drag(card, const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(find.text('Other subdivision'), findsOneWidget);
    expect(fixture.mapState!.panBounds, isNull);
    await tester.tap(find.byTooltip('Show region ranking'));
    await tester.pumpAndSettle();
    expect(names(), ['Other subdivision', 'Test subdivision']);
    await tester.tap(sortBy('Unlock rate'));
    await tester.pumpAndSettle();
    expect(names(), ['Test subdivision', 'Other subdivision']);
    await tester.tap(find.byTooltip('Hide ranking'));
    await tester.pumpAndSettle();
    await tester.drag(card, const Offset(180, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show region ranking'));
    await tester.pumpAndSettle();
    expect(names(), ['China', 'Canada']);
  });

  testWidgets('system Back returns through the country card and the ranking', (
    tester,
  ) async {
    final fixture = _Fixture();
    await fixture.manager.initialize();
    var closed = 0;
    final key = GlobalKey<AchievementRegionExplorerState>();
    await _pumpApp(
      tester,
      PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) key.currentState?.requestBack();
        },
        child: fixture.page(key: key, onClose: () => closed++),
      ),
    );
    await tester.tap(find.text('China'));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(AchievementRegionCard),
      const Offset(-180, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test subdivision'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('China'), findsOneWidget);
    expect(find.byType(AchievementRegionSortControl), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AchievementRegionSortControl), findsOneWidget);
    expect(closed, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(closed, 1);
  });

  for (final (size, keyboard, folded) in [
    (const Size(390, 800), 0.0, false),
    (const Size(900, 500), 0.0, false),
    (const Size(390, 800), 300.0, false),
    (const Size(900, 500), 0.0, true),
    (const Size(640, 240), 0.0, false),
  ]) {
    testWidgets(
      'the expanded ranking fits above the bottom inset at $size, keyboard $keyboard, folded $folded',
      (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final fixture = _Fixture();
        await fixture.manager.initialize();
        if (folded) {
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
        }
        var mapTaps = 0;
        await _pumpApp(
          tester,
          Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => mapTaps++,
              ),
              DuoHardwareScope(
                hardware: folded
                    ? const DuoHardware(
                        hasHinge: true,
                        status: DuoHingeStatus.partiallyOpen,
                        folds: [
                          DuoRegion(
                            Rect.fromLTWH(450, 0, 20, 500),
                            isActive: true,
                          ),
                        ],
                      )
                    : DuoHardware.none,
                child: DuoBarScope(
                  edge: folded ? DuoBarEdge.horizontal : DuoBarEdge.unknown,
                  child: fixture.page(longList: true, onClose: () {}),
                ),
              ),
            ],
          ),
          scale: 2,
          padding: const EdgeInsets.only(bottom: 34),
          keyboardInset: keyboard,
        );
        final map = tester.getRect(find.byKey(_map));
        final card = tester.getRect(find.byType(AchievementRegionCard));
        final sort = find.byType(AchievementRegionSortControl);
        final list = tester.getRect(find.byType(ListView));
        expect(card.bottom, lessThanOrEqualTo(size.height - keyboard - 34));
        expect(list.height, greaterThan(0));
        expect(tester.getBottomLeft(sort).dy, lessThanOrEqualTo(list.top + 1));
        if (folded) expect(card.left, greaterThanOrEqualTo(470));
        final mapPoint = Offset(card.center.dx, (card.top + map.top) / 2);
        await tester.tapAt(mapPoint);
        expect(mapTaps, 1);
        await tester.tap(
          find.descendant(of: sort, matching: find.text('Unlock rate')),
        );
        await tester.pumpAndSettle();
        expect(fixture.geometryAttempts, 0);
        expect(fixture.mapState!.flyToBounds, isNull);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (size, safeInsets) in [
    (const Size(390, 800), const EdgeInsets.only(top: 60, bottom: 34)),
    (const Size(900, 500), const EdgeInsets.fromLTRB(47, 0, 51, 22)),
  ]) {
    testWidgets(
      'embedded Explorer leaves the retained map interactive at $size',
      (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final fixture = _Fixture();
        await fixture.manager.initialize();
        final explorerOpen = ValueNotifier(false);
        addTearDown(explorerOpen.dispose);
        var mapDowns = 0;
        var mapTaps = 0;
        var mapPan = Offset.zero;
        await _pumpApp(
          tester,
          AppNavigationShell(
            navigationVisible: false,
            navigationBuilder: (_, {required axis}) => const SizedBox.shrink(),
            retainedMap: Listener(
              onPointerDown: (_) => mapDowns++,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => mapTaps++,
                onPanUpdate: (details) => mapPan += details.delta,
              ),
            ),
            bodyBuilder: ({required topSafeArea, required bottomSafeArea}) =>
                ValueListenableBuilder(
                  valueListenable: explorerOpen,
                  builder: (context, open, _) => Stack(
                    fit: StackFit.expand,
                    children: [
                      const SizedBox.expand(),
                      if (open)
                        fixture.page(
                          chrome: true,
                          onClose: () => explorerOpen.value = false,
                        ),
                    ],
                  ),
                ),
          ),
          padding: safeInsets,
        );

        const mapPoint = Offset(100, 160);
        const forward = Offset(140, 0);
        await tester.dragFrom(mapPoint, forward);
        final homePan = mapPan.dx;
        expect(homePan, greaterThan(100));
        explorerOpen.value = true;
        await tester.pumpAndSettle();
        mapDowns = 0;
        mapPan = Offset.zero;

        final viewport = tester.getRect(find.byKey(_map));
        expect(viewport.left, safeInsets.left);
        expect(viewport.right, size.width - safeInsets.right);
        expect(viewport.bottom, size.height - safeInsets.bottom);
        final back = find.byType(MapGlassBackButton);
        expect(tester.getRect(back).bottom, lessThan(viewport.top));
        expect(viewport.top, greaterThan(safeInsets.top));
        final backBounds = tester.getRect(back);
        await tester.tapAt(Offset(backBounds.right + 4, backBounds.center.dy));
        expect(mapTaps, 1);
        mapDowns = 0;
        mapTaps = 0;

        final revision = fixture.mapState!.cameraRevision;
        await tester.tap(find.text('Unlock rate'));
        await tester.pumpAndSettle();
        expect(mapDowns, 0);

        await tester.dragFrom(mapPoint, forward);
        final explorerPan = mapPan.dx;
        expect(
          explorerPan,
          closeTo(homePan, .01),
          reason: 'Hit path: ${tester.hitTestOnBinding(mapPoint)}',
        );
        await tester.dragFrom(mapPoint + forward, -forward);
        expect(mapPan.dx, closeTo(0, .01));
        await tester.tapAt(mapPoint);
        expect(mapTaps, 1);
        expect(mapDowns, 3);
        expect(fixture.mapState!.cameraRevision, revision);

        await tester.tap(find.byType(MapCopyrightButton));
        await tester.pumpAndSettle();
        expect(fixture.attributionReads, 1);
        await tester.ensureVisible(find.text('Canada'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Canada'));
        await tester.pumpAndSettle();
        expect(fixture.mapState!.featureGeojson, _polygon);
        expect(mapDowns, 3);

        // The map still accepts taps with the country card open.
        await tester.tapAt(mapPoint);
        expect(mapTaps, 2);
        expect(mapDowns, 4);
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(explorerOpen.value, isFalse);
        expect(mapDowns, 4);
      },
    );
  }

  for (final rawChildren in [false, true]) {
    testWidgets(
      'an empty child ranking distinguishes supported stats ($rawChildren)',
      (tester) async {
        final fixture = _Fixture();
        await fixture.manager.initialize();
        await _pumpApp(tester, fixture.page(rawChildren: rawChildren));
        await tester.tap(find.text('China'));
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(AchievementRegionCard),
          const Offset(-180, 0),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            rawChildren ? 'No subdivisions unlocked yet.' : 'Subdivision statistics are not yet available for this region.',
          ),
          findsOneWidget,
        );
        await tester.drag(
          find.byType(AchievementRegionCard),
          const Offset(180, 0),
        );
        await tester.pumpAndSettle();
        expect(find.text('China'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'a missing country outline leaves the ranking and retry accessible',
    (tester) async {
      final fixture = _Fixture(failOnce: true, missingChinaOutline: true);
      await fixture.manager.initialize();
      await _pumpApp(tester, fixture.page());
      await tester.tap(find.text('Canada'));
      await tester.pumpAndSettle();
      expect(find.text('Could not load the region outline.'), findsOneWidget);
      expect(fixture.mapState!.flyToBounds, isNull);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(fixture.mapState!.featureGeojson, _polygon);
      await tester.tap(find.byTooltip('Show region ranking'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AchievementRegionAreaListTile),
          matching: find.text('China'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Region outline unavailable.'), findsOneWidget);
      expect(fixture.mapState!.flyToBounds, isNull);
      expect(find.byTooltip('Show region ranking'), findsOneWidget);
    },
  );

  testWidgets(
    'the country ranking filters locked countries and handles an empty world',
    (tester) async {
      final fixture = _Fixture();
      await fixture.manager.initialize();
      await _pumpApp(tester, fixture.page(rootRows: {_a: _row('Canada', 0)}));
      expect(find.byType(AchievementRegionAreaListTile), findsNothing);
      expect(fixture.geometryAttempts, 0);
      expect(fixture.mapState!.flyToBounds, isNull);
      expect(find.byType(AchievementRegionCard), findsOneWidget);
    },
  );

  testWidgets(
    'large text leaves country names and the chosen country metrics accessible',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const name = 'South Georgia & South Sandwich Islands';
      final fixture = _Fixture();
      await fixture.manager.initialize();
      await _pumpApp(
        tester,
        fixture.page(rootRows: {_a: _row('country.SGS', 4, flagCode: 'SGS')}),
        scale: 2.5,
      );
      expect(find.byType(AchievementCountryFlagBadge), findsOneWidget);
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      expect(find.text('4.00 km²'), findsOneWidget);
      expect(find.text('50.000%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

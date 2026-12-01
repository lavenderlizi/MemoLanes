import { LngLatBounds } from "maplibre-gl";
import { FlutterBridge } from "../../static/flutter-bridge";
import { createMapControllerFixture, waitForIdle } from "./map-fixture";

export async function checkAchievementGlobe(check) {
  const previous = window.EXTERNAL_PARAMS;
  const previousTap = window.onMapTap;
  window.EXTERNAL_PARAMS = { cgi_endpoint: ".", achievement_map_document: 41 };
  const { controller, map, dispose } = createMapControllerFixture({
    lng: "120",
    lat: "30",
    zoom: "2",
    fog_density: "0",
    map_style: {
      version: 8,
      sources: {
        places: {
          type: "geojson",
          data: {
            type: "FeatureCollection",
            features: [
              [120, 30],
              [-60, -30],
            ].map((coordinates, i) => ({
              type: "Feature",
              properties: { color: i === 0 ? "#ff0000" : "#0000ff" },
              geometry: { type: "Point", coordinates },
            })),
          },
        },
      },
      layers: [
        {
          id: "base",
          type: "background",
          paint: { "background-color": "#808080" },
        },
        {
          id: "places",
          type: "circle",
          source: "places",
          paint: {
            "circle-radius": 12,
            "circle-color": ["get", "color"],
          },
        },
      ],
    },
  });
  try {
    await controller.initialize();
    new FlutterBridge(controller).initialize();
    await waitForIdle(map);
    const original = JSON.parse(window.getCurrentMapView());
    window.setMapTapEnabled(41, 1, true);
    const tap = new Promise((resolve) => {
      window.onMapTap = {
        postMessage: (message) => resolve(JSON.parse(message)),
      };
    });
    const surface = map.getCanvas();
    const rect = surface.getBoundingClientRect();
    for (const type of ["pointerdown", "pointerup"]) {
      surface.dispatchEvent(
        new PointerEvent(type, {
          pointerId: 1,
          button: 0,
          clientX: rect.left + rect.width / 2,
          clientY: rect.top + rect.height / 2,
        }),
      );
    }
    const picked = await tap;
    check(
      Math.abs(picked.lng - original.lng) < 0.001 &&
        Math.abs(picked.lat - original.lat) < 0.001,
      "a globe tap reports the touched coordinate",
    );
    const pair = new Image();
    pair.src = await window.captureAchievementGlobe();
    await pair.decode();
    check(pair.width === pair.height * 2, "two square hemisphere frames");
    const canvas = document.createElement("canvas");
    canvas.width = pair.width;
    canvas.height = pair.height;
    const context = canvas.getContext("2d");
    context.drawImage(pair, 0, 0);
    const pixel = (x) => context.getImageData(x, pair.height / 2, 1, 1).data;
    const front = pixel(pair.width / 4),
      back = pixel((3 * pair.width) / 4);
    check(
      front[0] > front[2] && back[2] > back[0],
      "opposite landmarks appear on the correct hemispheres",
    );
    const restored = JSON.parse(window.getCurrentMapView());
    check(
      ["lng", "lat", "zoom"].every(
        (key) => Math.abs(original[key] - restored[key]) < 0.00001,
      ),
      "export restores the viewed globe",
    );

    controller.setRegionPanBounds(new LngLatBounds([74, 18], [135, 54]));
    map.jumpTo({ center: [-80, 70], zoom: 0 });
    const constrained = map.getCenter();
    check(
      constrained.lng >= 74 &&
        constrained.lng <= 135 &&
        constrained.lat <= 54 &&
        map.getZoom() > 0,
      "subdivision view stays inside its parent",
    );
    controller.setRegionPanBounds(null);
    map.jumpTo({ center: [-80, 40], zoom: 2 });
    check(
      Math.abs(map.getCenter().lng + 80) < 0.00001,
      "country cards can cross continents",
    );
    return "Achievement globe pair, camera restoration and parent navigation limits";
  } finally {
    dispose();
    window.EXTERNAL_PARAMS = previous;
    window.onMapTap = previousTap;
  }
}

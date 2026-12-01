import type { JumpToOptions, Map } from "maplibre-gl";

export function captureMapScreenshot(
  map: Pick<Map, "on" | "off" | "triggerRepaint" | "getCanvas">,
): Promise<string> {
  return readFrame(map, () => map.getCanvas().toDataURL("image/png"));
}

function readFrame<T>(
  map: Pick<Map, "on" | "off" | "triggerRepaint">,
  read: () => T,
  ready: () => boolean = () => true,
): Promise<T> {
  return new Promise((resolve, reject) => {
    const cleanup = () => {
      clearTimeout(timeout);
      map.off("render", onRender);
      map.off("remove", removed);
    };
    const removed = () => {
      cleanup();
      reject(new Error("Map removed during screenshot"));
    };
    const onRender = () => {
      try {
        if (!ready()) return;
        cleanup();
        // Read in the render callback before WebGL clears the drawing buffer.
        resolve(read());
      } catch (error) {
        cleanup();
        reject(error);
      }
    };
    const timeout = setTimeout(() => {
      cleanup();
      reject(new Error("Map screenshot timed out"));
    }, 10000);
    map.on("render", onRender);
    map.on("remove", removed);
    map.triggerRepaint();
  });
}

// Fit the globe's perspective silhouette into a circle of the given diameter.
export function globeZoom(
  map: Map,
  latitude: number,
  diameter: number,
): number {
  const distance =
    map.getCanvas().clientHeight /
    (2 * Math.tan((map.getVerticalFieldOfView() * Math.PI) / 360));
  const half = diameter / 2;
  const depth = (half * half) / distance;
  const radius = depth + Math.hypot(depth, half);
  const latitudeScale = Math.cos(
    (Math.min(Math.abs(latitude), 85.051129) * Math.PI) / 180,
  );
  return Math.log2((2 * Math.PI * radius * latitudeScale) / 512);
}

export async function captureGlobePair(
  map: Map,
  jumpTo: (camera: JumpToOptions) => void,
  refreshTracks: () => Promise<boolean | null>,
  tracksReady: () => boolean,
  isCurrent: () => boolean,
): Promise<string> {
  map.stop();
  const original = {
    center: map.getCenter(),
    zoom: map.getZoom(),
    padding: map.getPadding(),
    pitch: map.getPitch(),
    bearing: map.getBearing(),
    roll: map.getRoll(),
  };
  const canvas = map.getCanvas();
  const width = canvas.width,
    height = canvas.height;
  const side = Math.min(width, height);
  const output = document.createElement("canvas");
  output.width = 2 * side;
  output.height = side;
  const ctx = output.getContext("2d");
  if (!ctx || !side) throw new Error("Globe screenshot canvas unavailable");
  const cover = document.createElement("canvas");
  cover.width = width;
  cover.height = height;
  cover.style.cssText =
    "position:absolute;inset:0;width:100%;height:100%;background:black;pointer-events:none";
  await readFrame(map, () => cover.getContext("2d")?.drawImage(canvas, 0, 0));
  canvas.parentElement?.append(cover);
  const { lng, lat } = original.center;
  const zoom = globeZoom(
    map,
    lat,
    Math.min(canvas.clientWidth, canvas.clientHeight) * 0.88,
  );
  try {
    for (let i = 0; i < 2; i++) {
      if (!isCurrent()) throw new Error("Map camera changed");
      jumpTo({
        center: i === 0 ? [lng, lat] : [((lng + 360) % 360) - 180, -lat],
        zoom,
        pitch: 0,
        roll: 0,
        bearing: original.bearing,
        padding: { left: 0, right: 0, top: 0, bottom: 0 },
      });
      // A remote basemap can stay pending offline. Give its visible tiles time
      // to arrive while still allowing export of the local globe and tracks.
      let refreshTimeout: ReturnType<typeof setTimeout> | undefined;
      try {
        const refreshed = await Promise.race([
          refreshTracks(),
          new Promise<never>((_, reject) => {
            refreshTimeout = setTimeout(
              () => reject(new Error("Globe tracks timed out")),
              5000,
            );
          }),
        ]);
        if (refreshed === null) throw new Error("Globe tracks unavailable");
      } finally {
        clearTimeout(refreshTimeout);
      }
      let allowLocal = false;
      const fallback = setTimeout(() => {
        allowLocal = true;
        map.triggerRepaint();
      }, 1800);
      try {
        await readFrame(
          map,
          () => {
            if (
              !isCurrent() ||
              width !== canvas.width ||
              height !== canvas.height
            )
              throw new Error("Map changed during screenshot");
            ctx.drawImage(
              canvas,
              (width - side) / 2,
              (height - side) / 2,
              side,
              side,
              i * side,
              0,
              side,
              side,
            );
          },
          () => tracksReady() && (allowLocal || map.areTilesLoaded()),
        );
      } finally {
        clearTimeout(fallback);
      }
    }
    return output.toDataURL("image/png");
  } finally {
    try {
      if (isCurrent()) {
        jumpTo(original);
        await readFrame(map, () => undefined);
      }
    } finally {
      cover.remove();
    }
  }
}

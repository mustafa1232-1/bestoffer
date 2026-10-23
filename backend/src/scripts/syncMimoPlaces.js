/* eslint-disable no-console */
import { ensureMimoStore, closeMimoStore, mq } from "../config/mimo-db.js";
import { upsertMimoPlaces } from "../modules/mimo/mimo.places.js";

const configuredEndpoint = String(process.env.MIMO_OVERPASS_URL || "").trim();
const endpoints = configuredEndpoint
  ? [configuredEndpoint]
  : ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter"];
const presetArg = process.argv.find((value) => value.startsWith("--preset="))?.split("=")[1];
const preset = String(presetArg || process.env.MIMO_PLACES_PRESET || "bismayah").trim().toLowerCase();
const PRESET_BOXES = Object.freeze({
  bismayah: ["33.10,44.50,33.30,44.78"],
  // Baghdad metro, tiled to keep each Overpass response bounded and retryable.
  baghdad: [
    "33.10,44.10,33.22,44.25", "33.10,44.25,33.22,44.40", "33.10,44.40,33.22,44.55", "33.10,44.55,33.22,44.70",
    "33.22,44.10,33.34,44.25", "33.22,44.25,33.34,44.40", "33.22,44.40,33.34,44.55", "33.22,44.55,33.34,44.70",
    "33.34,44.10,33.46,44.25", "33.34,44.25,33.46,44.40", "33.34,44.40,33.46,44.55", "33.34,44.55,33.46,44.70",
    "33.46,44.10,33.58,44.25", "33.46,44.25,33.58,44.40", "33.46,44.40,33.58,44.55", "33.46,44.55,33.58,44.70",
  ],
});
const requestedBoxes = String(process.env.MIMO_PLACES_BBOX || "").trim();
const boxes = requestedBoxes
  ? requestedBoxes.split("|").map((value) => value.trim()).filter(Boolean)
  : (PRESET_BOXES[preset] || PRESET_BOXES.bismayah);
if (!PRESET_BOXES[preset] && !requestedBoxes) throw new Error(`UNKNOWN_PLACES_PRESET:${preset}`);
const baseScope = String(process.env.MIMO_PLACES_SCOPE || preset).trim();

const overpassQueryFor = (bbox) => `[out:json][timeout:120];
(
  nwr["name"](${bbox});
  nwr["official_name"](${bbox});
  nwr["alt_name"](${bbox});
  nwr["amenity"](${bbox});
  nwr["shop"](${bbox});
  nwr["healthcare"](${bbox});
  nwr["place"](${bbox});
  way["highway"]["name"](${bbox});
  nwr["public_transport"](${bbox});
);
out center tags;`;

const splitNames = (value) => String(value || "")
  .split(/[;،]/u)
  .map((item) => item.trim())
  .filter(Boolean);

function kindOf(tags = {}) {
  if (tags.highway) return tags.highway === "bus_stop" ? "transport_stop" : "street";
  if (tags.shop) return "shop";
  if (tags.healthcare || ["hospital", "clinic", "pharmacy", "doctors", "dentist"].includes(tags.amenity)) return "healthcare";
  if (["school", "kindergarten", "college", "university", "library"].includes(tags.amenity)) return `education:${tags.amenity}`;
  if (tags.amenity === "place_of_worship") return tags.religion === "muslim" ? "mosque" : "place_of_worship";
  if (tags.amenity) return `amenity:${tags.amenity}`;
  if (tags.public_transport) return "transport_stop";
  if (tags.place) return `area:${tags.place}`;
  if (tags.leisure) return `leisure:${tags.leisure}`;
  if (tags.tourism) return `tourism:${tags.tourism}`;
  return "place";
}

function mapElement(element) {
  const tags = element.tags || {};
  const latitude = Number(element.lat ?? element.center?.lat);
  const longitude = Number(element.lon ?? element.center?.lon);
  const name = tags["name:ar"] || tags.name || tags.official_name || tags["name:en"];
  if (!name || !Number.isFinite(latitude) || !Number.isFinite(longitude)) return null;
  const aliases = [...new Set([
    tags.name, tags["name:ar"], tags["name:en"], tags["name:ku"], tags["name:ckb"], tags.official_name,
    ...splitNames(tags.alt_name), ...splitNames(tags.loc_name),
    ...splitNames(tags.short_name), ...splitNames(tags.old_name), tags.ref,
  ].map((value) => String(value || "").trim()).filter(Boolean))];
  const address = [
    tags["addr:housenumber"], tags["addr:street"], tags["addr:place"],
    tags["addr:suburb"], tags["addr:city"],
  ].filter(Boolean).join("، ");
  return {
    sourceId: `${element.type}:${element.id}`,
    kind: kindOf(tags),
    name,
    nameAr: tags["name:ar"] || null,
    nameEn: tags["name:en"] || null,
    officialName: tags.official_name || tags.name || null,
    aliases,
    address: address || null,
    latitude,
    longitude,
    tags,
    confidence: tags.official_name || tags["name:ar"] ? 0.9 : 0.8,
    sourceUpdatedAt: element.timestamp || null,
  };
}

const wait = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));

async function fetchOverpass(bbox) {
  let lastError = null;
  for (let attempt = 0; attempt < 4; attempt += 1) {
    const endpoint = endpoints[attempt % endpoints.length];
    try {
      const response = await fetch(endpoint, {
        method: "POST",
        headers: {
          "content-type": "application/x-www-form-urlencoded;charset=UTF-8",
          "user-agent": "Maslaki-Mimo-Places/1.1 (support@maslaki.app)",
        },
        body: new URLSearchParams({ data: overpassQueryFor(bbox) }),
        signal: AbortSignal.timeout(150_000),
      });
      if (!response.ok) throw new Error(`OVERPASS_HTTP_${response.status}`);
      return response.json();
    } catch (error) {
      lastError = error;
      if (attempt < 3) await wait(3_000 * (attempt + 1));
    }
  }
  throw lastError || new Error("OVERPASS_UNAVAILABLE");
}

async function syncBox(bbox, index) {
  const scope = `${baseScope}:${index + 1}/${boxes.length}:${bbox}`;
  const run = await mq(
    `INSERT INTO mimo_ai.place_sync_run (source, scope, status)
     VALUES ('openstreetmap', $1, 'running') RETURNING id`,
    [scope],
  );
  const runId = Number(run.rows[0].id);
  try {
    const payload = await fetchOverpass(bbox);
    const places = (payload.elements || []).map(mapElement).filter(Boolean);
    const imported = await upsertMimoPlaces(places);
    await mq(
      `UPDATE mimo_ai.place_sync_run
          SET status='complete', imported_count=$2, finished_at=NOW()
        WHERE id=$1`,
      [runId, imported],
    );
    console.log(JSON.stringify({ status: "complete", scope, imported }));
    return imported;
  } catch (error) {
    await mq(
      `UPDATE mimo_ai.place_sync_run
          SET status='failed', error_text=$2, finished_at=NOW()
        WHERE id=$1`,
      [runId, String(error?.message || error).slice(0, 1000)],
    ).catch(() => {});
    throw error;
  }
}

async function main() {
  await ensureMimoStore();
  let imported = 0;
  for (let index = 0; index < boxes.length; index += 1) {
    imported += await syncBox(boxes[index], index);
    if (index + 1 < boxes.length) await wait(1_500);
  }
  console.log(JSON.stringify({ status: "complete", preset, boxes: boxes.length, imported }));
}

main().finally(() => closeMimoStore()).catch((error) => {
  console.error(error);
  process.exitCode = 1;
});

/* eslint-disable no-console */
import { ensureMimoStore, closeMimoStore, mq } from "../config/mimo-db.js";
import { upsertMimoPlaces } from "../modules/mimo/mimo.places.js";

const endpoint = String(process.env.MIMO_OVERPASS_URL || "https://overpass-api.de/api/interpreter").trim();
const bbox = String(process.env.MIMO_PLACES_BBOX || "33.10,44.50,33.30,44.78").trim();
const scope = String(process.env.MIMO_PLACES_SCOPE || `bismayah:${bbox}`).trim();

const overpassQuery = `[out:json][timeout:120];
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
  if (["school", "kindergarten", "college", "university", "library"].includes(tags.amenity)) return "education";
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
    tags.name, tags["name:ar"], tags["name:en"], tags.official_name,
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

async function main() {
  await ensureMimoStore();
  const run = await mq(
    `INSERT INTO mimo_ai.place_sync_run (source, scope, status)
     VALUES ('openstreetmap', $1, 'running') RETURNING id`,
    [scope],
  );
  const runId = Number(run.rows[0].id);
  try {
    const response = await fetch(endpoint, {
      method: "POST",
      headers: {
        "content-type": "application/x-www-form-urlencoded;charset=UTF-8",
        "user-agent": "Maslaki-Mimo-Places/1.0 (support@maslaki.app)",
      },
      body: new URLSearchParams({ data: overpassQuery }),
      signal: AbortSignal.timeout(150_000),
    });
    if (!response.ok) throw new Error(`OVERPASS_HTTP_${response.status}`);
    const payload = await response.json();
    const places = (payload.elements || []).map(mapElement).filter(Boolean);
    const imported = await upsertMimoPlaces(places);
    await mq(
      `UPDATE mimo_ai.place_sync_run
          SET status='complete', imported_count=$2, finished_at=NOW()
        WHERE id=$1`,
      [runId, imported],
    );
    console.log(JSON.stringify({ status: "complete", scope, imported }));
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

main().finally(() => closeMimoStore()).catch((error) => {
  console.error(error);
  process.exitCode = 1;
});

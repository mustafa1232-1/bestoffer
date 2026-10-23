import { ensureMimoStore, mq } from "../../config/mimo-db.js";
import { loadDirectory } from "./mimo.directory.js";
import { rankMimoEntities } from "./mimo.entity-match.js";
import { normalizeMimoText } from "./mimo.normalize.js";

let cache = { expiresAt: 0, rows: [] };

const clean = (value, max = 240) => {
  const text = String(value ?? "").replace(/\s+/gu, " ").trim();
  return text ? text.slice(0, max) : null;
};

function rowNames(row) {
  return [...new Set([
    row.name, row.name_ar, row.name_en, row.official_name,
    ...(Array.isArray(row.aliases) ? row.aliases : []),
    ...(Array.isArray(row.verified_aliases) ? row.verified_aliases : []),
  ].map((value) => clean(value)).filter(Boolean))];
}

async function allStoredPlaces() {
  if (cache.expiresAt > Date.now()) return cache.rows;
  await ensureMimoStore();
  const result = await mq(
    `SELECT p.*,
            COALESCE(array_agg(pa.alias) FILTER (WHERE pa.status = 'verified'), '{}') AS verified_aliases
       FROM mimo_ai.place p
       LEFT JOIN mimo_ai.place_alias pa ON pa.place_id = p.id
      WHERE p.is_active = TRUE
      GROUP BY p.id
      ORDER BY p.confidence DESC, p.name ASC`,
  );
  cache = { expiresAt: Date.now() + 5 * 60_000, rows: result.rows };
  return cache.rows;
}

export function invalidateMimoPlaceCache() {
  cache = { expiresAt: 0, rows: [] };
}

function rankRows(query, rows, limit) {
  const candidates = [];
  for (const row of rows) {
    for (const name of rowNames(row)) candidates.push(`${name}\u0000${row.id}`);
  }
  const ranked = rankMimoEntities(
    query,
    candidates.map((value) => value.split("\u0000")[0]),
    { limit: Math.max(limit * 4, 20), threshold: 0.56 },
  );
  const scores = new Map(ranked.map((item) => [normalizeMimoText(item.value), item.score]));
  return rows
    .map((row) => ({
      row,
      score: Math.max(0, ...rowNames(row).map((name) => scores.get(normalizeMimoText(name)) || 0)),
    }))
    .filter((item) => item.score > 0)
    .sort((a, b) => b.score - a.score || Number(b.row.confidence) - Number(a.row.confidence))
    .slice(0, limit);
}

export async function searchMimoPlaces(query, {
  limit = 8,
  directoryDeps,
  storedRows = null,
  directoryValue = null,
} = {}) {
  const text = clean(query, 160);
  if (!text) return [];
  const safeLimit = Math.max(1, Math.min(15, Number(limit) || 8));
  const [stored, directory] = await Promise.all([
    storedRows == null ? allStoredPlaces().catch(() => []) : storedRows,
    directoryValue == null
      ? loadDirectory(directoryDeps).catch(() => ({ stores: [], services: [] }))
      : directoryValue,
  ]);
  const external = rankRows(text, stored, safeLimit).map(({ row, score }) => ({
    id: `place:${row.id}`,
    name: row.name_ar || row.name,
    officialName: row.official_name || row.name,
    aliases: rowNames(row).filter((name) => name !== row.name).slice(0, 8),
    kind: row.kind,
    address: row.address_text || null,
    latitude: Number(row.latitude),
    longitude: Number(row.longitude),
    source: row.source,
    confidence: Math.round(score * 1000) / 1000,
  }));
  const appRows = [
    ...(directory.stores || []).map((item) => ({ ...item, _kind: "shop", _source: "maslaki_store" })),
    ...(directory.services || []).map((item) => ({ ...item, _kind: "service", _source: "maslaki_service" })),
  ];
  const app = rankRows(text, appRows.map((item, index) => ({
    id: index + 1,
    name: item.name,
    aliases: [item.provider, item.category, item.subcategory, item.area].filter(Boolean),
    confidence: 1,
    _item: item,
  })), safeLimit).map(({ row, score }) => ({
    id: `${row._item._source}:${row._item.id}`,
    name: row._item.name,
    officialName: row._item.name,
    aliases: row.aliases,
    kind: row._item._kind,
    address: row._item.area || null,
    latitude: Number.isFinite(Number(row._item.lat)) ? Number(row._item.lat) : null,
    longitude: Number.isFinite(Number(row._item.lng)) ? Number(row._item.lng) : null,
    source: row._item._source,
    confidence: Math.round(score * 1000) / 1000,
  }));
  return [...app, ...external]
    .sort((a, b) => b.confidence - a.confidence)
    .filter((item, index, all) => all.findIndex((other) =>
      normalizeMimoText(other.name) === normalizeMimoText(item.name)
      && Math.abs((other.latitude || 0) - (item.latitude || 0)) < 0.0002
      && Math.abs((other.longitude || 0) - (item.longitude || 0)) < 0.0002
    ) === index)
    .slice(0, safeLimit);
}

export async function upsertMimoPlaces(places, { source = "openstreetmap" } = {}) {
  await ensureMimoStore();
  let imported = 0;
  for (const place of places || []) {
    const latitude = Number(place.latitude);
    const longitude = Number(place.longitude);
    const name = clean(place.name);
    const sourceId = clean(place.sourceId, 120);
    if (!name || !sourceId || !Number.isFinite(latitude) || !Number.isFinite(longitude)) continue;
    await mq(
      `INSERT INTO mimo_ai.place
         (source, source_id, kind, name, name_ar, name_en, official_name, aliases,
          address_text, latitude, longitude, tags, confidence, source_updated_at, updated_at)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12::jsonb,$13,$14,NOW())
       ON CONFLICT (source, source_id) DO UPDATE SET
         kind=EXCLUDED.kind, name=EXCLUDED.name, name_ar=EXCLUDED.name_ar,
         name_en=EXCLUDED.name_en, official_name=EXCLUDED.official_name,
         aliases=EXCLUDED.aliases, address_text=EXCLUDED.address_text,
         latitude=EXCLUDED.latitude, longitude=EXCLUDED.longitude,
         tags=EXCLUDED.tags, confidence=EXCLUDED.confidence,
         source_updated_at=EXCLUDED.source_updated_at, is_active=TRUE, updated_at=NOW()`,
      [source, sourceId, clean(place.kind, 60) || "place", name, clean(place.nameAr),
       clean(place.nameEn), clean(place.officialName), place.aliases || [], clean(place.address),
       latitude, longitude, JSON.stringify(place.tags || {}), Number(place.confidence) || 0.8,
       place.sourceUpdatedAt || null],
    );
    imported += 1;
  }
  invalidateMimoPlaceCache();
  return imported;
}

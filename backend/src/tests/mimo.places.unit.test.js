import assert from "node:assert/strict";
import test from "node:test";

import { searchMimoPlaces } from "../modules/mimo/mimo.places.js";

test("place search understands official, common and misspelled names", async () => {
  const rows = [{
    id: 1,
    name: "Bismayah New City",
    name_ar: "مدينة بسماية الجديدة",
    name_en: "Bismayah New City",
    official_name: "مدينة بسماية الجديدة",
    aliases: ["بسماية", "مدينة بسمايه", "مجمع بسماية"],
    verified_aliases: ["المدينة الجديدة"],
    kind: "area:city",
    latitude: 33.193,
    longitude: 44.621,
    source: "openstreetmap",
    confidence: 0.9,
  }];
  const result = await searchMimoPlaces("مدينه بسمايه", {
    storedRows: rows,
    directoryValue: { stores: [], services: [] },
  });
  assert.equal(result[0]?.name, "مدينة بسماية الجديدة");
  assert.equal(result[0]?.officialName, "مدينة بسماية الجديدة");
  assert.equal(result[0]?.source, "openstreetmap");
  assert.equal(result[0]?.latitude, 33.193);
});

test("place search merges live Maslaki shops and services", async () => {
  const result = await searchMimoPlaces("سوبرماركت النور", {
    storedRows: [],
    directoryValue: {
      stores: [{ id: 7, name: "سوبرماركت النور", area: "قطاع A7", lat: 33.2, lng: 44.6 }],
      services: [{ id: 4, name: "كهربائي النور", provider: "أبو علي", area: "A8" }],
    },
  });
  assert.equal(result[0]?.id, "maslaki_store:7");
  assert.equal(result[0]?.kind, "shop");
  assert.equal(result[0]?.address, "قطاع A7");
});

test("place search does not invent a weak unrelated match", async () => {
  const result = await searchMimoPlaces("مطار", {
    storedRows: [{ id: 1, name: "مدرسة الأمل", aliases: [], kind: "education", latitude: 1, longitude: 2 }],
    directoryValue: { stores: [], services: [] },
  });
  assert.deepEqual(result, []);
});

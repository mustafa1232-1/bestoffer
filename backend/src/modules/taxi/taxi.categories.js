// Taxi ride categories chosen by the customer, and the service category each
// captain is assigned by the admin. A ride reaches only matching captains:
//   regular -> general, men_only
//   women   -> women_only
//   junior  -> kids
export const TAXI_RIDE_CATEGORIES = Object.freeze(["regular", "women", "junior"]);
export const TAXI_CAPTAIN_SERVICE_CATEGORIES = Object.freeze([
  "general",
  "women_only",
  "kids",
  "men_only",
]);

const SERVED_BY = Object.freeze({
  regular: Object.freeze(["general", "men_only"]),
  women: Object.freeze(["women_only"]),
  junior: Object.freeze(["kids"]),
});

export function normalizeRideCategory(value) {
  const v = String(value ?? "").trim().toLowerCase();
  return TAXI_RIDE_CATEGORIES.includes(v) ? v : "regular";
}

export function normalizeCaptainServiceCategory(value) {
  const v = String(value ?? "").trim().toLowerCase();
  return TAXI_CAPTAIN_SERVICE_CATEGORIES.includes(v) ? v : "general";
}

export function captainServesRideCategory(captainCategory, rideCategory) {
  return SERVED_BY[normalizeRideCategory(rideCategory)].includes(
    normalizeCaptainServiceCategory(captainCategory)
  );
}

// SQL boolean: does the captain category expression serve the ride category
// expression? Both may be NULL (legacy rows), which read as regular/general.
export function captainServesRideSql(captainCategoryExpr, rideCategoryExpr) {
  const cap = `COALESCE(${captainCategoryExpr}, 'general')`;
  const ride = `COALESCE(${rideCategoryExpr}, 'regular')`;
  return `(
    (${ride} = 'regular' AND ${cap} IN ('general', 'men_only'))
    OR (${ride} = 'women' AND ${cap} = 'women_only')
    OR (${ride} = 'junior' AND ${cap} = 'kids')
  )`;
}

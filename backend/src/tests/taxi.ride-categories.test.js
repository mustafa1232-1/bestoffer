import "dotenv/config";

import assert from "node:assert/strict";
import test from "node:test";

import { q } from "../config/db.js";
import { createUser } from "../modules/auth/auth.repo.js";
import * as taxiRepo from "../modules/taxi/taxi.repo.js";
import * as taxiService from "../modules/taxi/taxi.service.js";
import { hashPin } from "../shared/utils/hash.js";

function makeSuffix(prefix = "") {
  return `${prefix}${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;
}

const phoneSalt = Math.floor(Math.random() * 1_000_000);

function makePhone(seed = 0) {
  const tail = String(Date.now() + Number(seed || 0) + phoneSalt).slice(-9);
  return `07${tail}`;
}

async function createTaxiUser({
  fullName,
  phone,
  role,
  block = "A",
  buildingNumber = "101",
  apartment = "1",
}) {
  const pinHash = await hashPin("1234");
  return createUser({
    fullName,
    username: makeSuffix("user_").slice(0, 32),
    phone,
    pinHash,
    block,
    buildingNumber,
    apartment,
    imageUrl: null,
    role,
    analyticsConsentGranted: true,
    analyticsConsentVersion: "taxi_negotiation_test_v1",
    analyticsConsentGrantedAt: new Date().toISOString(),
    chatQualityReviewConsent: true,
  });
}

async function seedCaptainReady(captainUserId, index) {
  await q(
    `UPDATE app_user
     SET delivery_account_approved = TRUE,
         taxi_account_approved = TRUE
     WHERE id = $1`,
    [Number(captainUserId)]
  );
  await q(
    `INSERT INTO taxi_captain_profile
      (
        user_id,
        vehicle_type,
        car_make,
        car_model,
        car_year,
        car_color,
        plate_number,
        is_active,
        rating_avg,
        rides_count
      )
     VALUES ($1, 'sedan', 'Toyota', 'Corolla', 2022, 'Silver', $2, TRUE, 4.8, 12)
     ON CONFLICT (user_id)
     DO UPDATE SET
       vehicle_type = EXCLUDED.vehicle_type,
       car_make = EXCLUDED.car_make,
       car_model = EXCLUDED.car_model,
       car_year = EXCLUDED.car_year,
       car_color = EXCLUDED.car_color,
       plate_number = EXCLUDED.plate_number,
       is_active = TRUE,
       rating_avg = EXCLUDED.rating_avg,
       rides_count = EXCLUDED.rides_count,
       updated_at = NOW()`,
    [Number(captainUserId), `TX-${String(index + 1).padStart(3, "0")}`]
  );

  await taxiRepo.upsertCaptainPresence({
    captainUserId,
    isOnline: true,
    latitude: 33.31456,
    longitude: 44.36611,
    headingDeg: 90,
    speedKmh: 0,
    accuracyM: 6,
    radiusM: 15000,
  });

  await taxiRepo.addCaptainRideCreditTopUp({
    captainUserId,
    ridesToAdd: 30,
    amountIqd: 20000,
    adminUserId: null,
    paymentMethod: "cash",
  });
}

async function cleanupRows({ userIds = [], rideIds = [] }) {
  const cleanUserIds = userIds
    .map((value) => Number(value))
    .filter((value) => Number.isFinite(value) && value > 0);
  const cleanRideIds = rideIds
    .map((value) => Number(value))
    .filter((value) => Number.isFinite(value) && value > 0);

  if (cleanRideIds.length > 0) {
    await q(
      `DELETE FROM app_notification
       WHERE COALESCE(payload->>'rideId', '') = ANY($1::text[])`,
      [cleanRideIds.map((value) => String(value))]
    );
    await q(
      `DELETE FROM taxi_ride_chat_message
       WHERE ride_request_id = ANY($1::bigint[])`,
      [cleanRideIds]
    );
    await q(
      `DELETE FROM taxi_ride_decline
       WHERE ride_request_id = ANY($1::bigint[])`,
      [cleanRideIds]
    );
    await q(
      `DELETE FROM taxi_ride_event
       WHERE ride_request_id = ANY($1::bigint[])`,
      [cleanRideIds]
    );
    await q(
      `DELETE FROM taxi_ride_location_log
       WHERE ride_request_id = ANY($1::bigint[])`,
      [cleanRideIds]
    );
    await q(
      `DELETE FROM taxi_ride_bid
       WHERE ride_request_id = ANY($1::bigint[])`,
      [cleanRideIds]
    );
    await q(`DELETE FROM taxi_ride_request WHERE id = ANY($1::bigint[])`, [
      cleanRideIds,
    ]);
  }

  if (cleanUserIds.length > 0) {
    await q(
      `DELETE FROM taxi_captain_presence
       WHERE captain_user_id = ANY($1::bigint[])`,
      [cleanUserIds]
    );
    await q(
      `DELETE FROM taxi_captain_profile
       WHERE user_id = ANY($1::bigint[])`,
      [cleanUserIds]
    );
    await q(
      `DELETE FROM taxi_captain_subscription
       WHERE captain_user_id = ANY($1::bigint[])`,
      [cleanUserIds]
    );
    await q(
      `DELETE FROM user_session
       WHERE user_id = ANY($1::bigint[])`,
      [cleanUserIds]
    );
    await q(
      `DELETE FROM app_notification
       WHERE user_id = ANY($1::bigint[])`,
      [cleanUserIds]
    );
    await q(`DELETE FROM app_user WHERE id = ANY($1::bigint[])`, [cleanUserIds]);
  }
}

async function seedRequestRide(customerUserId, rideLabel) {
  const result = await taxiService.createRideRequest(customerUserId, {
    pickupLatitude: 33.31456,
    pickupLongitude: 44.36611,
    dropoffLatitude: 33.32091,
    dropoffLongitude: 44.39118,
    pickupLabel: `${rideLabel} pickup`,
    dropoffLabel: `${rideLabel} dropoff`,
    proposedFareIqd: 15000,
    searchRadiusM: 15000,
    note: `${rideLabel}-note`,
  });
  const ride = result?.ride || result;
  const rideId = Number(ride?.id || 0);
  assert.ok(rideId > 0, `${rideLabel} ride id missing`);
  return { ride, rideId };
}

test("taxi ride categories reach only matching captains", async () => {
  const state = { userIds: [], rideIds: [] };
  try {
    const customer = await createTaxiUser({
      fullName: `Taxi Category Customer ${makeSuffix("cust-")}`,
      phone: makePhone(310),
      role: "user",
    });
    state.userIds.push(Number(customer.id));

    const categories = ["general", "women_only", "kids", "men_only"];
    const captainByCategory = {};
    for (let i = 0; i < categories.length; i += 1) {
      const captain = await createTaxiUser({
        fullName: `Taxi Category Captain ${i} ${makeSuffix("cap-")}`,
        phone: makePhone(320 + i),
        role: "taxi_captain",
      });
      state.userIds.push(Number(captain.id));
      await seedCaptainReady(captain.id, 300 + i);
      const out = await taxiService.adminSetCaptainServiceCategory({
        captainUserId: captain.id,
        serviceCategory: categories[i],
      });
      assert.equal(out.serviceCategory, categories[i]);
      captainByCategory[categories[i]] = Number(captain.id);
    }

    await assert.rejects(
      () =>
        taxiService.adminSetCaptainServiceCategory({
          captainUserId: captainByCategory.general,
          serviceCategory: "vip",
        }),
      (error) => error?.code === "VALIDATION_ERROR" || /VALIDATION_ERROR/.test(String(error?.message))
    );

    const expected = {
      regular: ["general", "men_only"],
      women: ["women_only"],
      junior: ["kids"],
    };

    for (const rideCategory of Object.keys(expected)) {
      const result = await taxiService.createRideRequest(customer.id, {
        pickupLatitude: 33.31456,
        pickupLongitude: 44.36611,
        dropoffLatitude: 33.32091,
        dropoffLongitude: 44.39118,
        pickupLabel: `${rideCategory} pickup`,
        dropoffLabel: `${rideCategory} dropoff`,
        proposedFareIqd: 5000,
        searchRadiusM: 15000,
        note: null,
        rideCategory,
      });
      const ride = result?.ride || result;
      state.rideIds.push(Number(ride.id));
      assert.equal(ride.rideCategory, rideCategory);

      const dispatched = await taxiRepo.listNearbyCaptainsForPickup({
        pickupLatitude: 33.31456,
        pickupLongitude: 44.36611,
        radiusM: 15000,
        limit: 200,
        rideCategory,
      });
      const dispatchedIds = new Set(dispatched.map((c) => c.captainUserId));
      for (const category of categories) {
        const captainId = captainByCategory[category];
        const shouldSee = expected[rideCategory].includes(category);
        assert.equal(
          dispatchedIds.has(captainId),
          shouldSee,
          `dispatch ${rideCategory} -> ${category}`
        );
        const feed = await taxiRepo.listNearbyOpenRidesForCaptain(captainId, {
          radiusM: 15000,
          limit: 200,
        });
        assert.equal(
          feed.some((item) => Number(item.id) === Number(ride.id)),
          shouldSee,
          `feed ${rideCategory} -> ${category}`
        );
      }

      const wrongCategory = categories.find(
        (category) => !expected[rideCategory].includes(category)
      );
      await assert.rejects(
        () =>
          taxiService.acceptRideByCaptain({
            captainUserId: captainByCategory[wrongCategory],
            rideId: ride.id,
          }),
        (error) => error?.status === 403
      );

      await taxiService.cancelRide({
        customerUserId: customer.id,
        rideId: ride.id,
        dto: { reasonCode: "changed_mind" },
      }).catch(() => {});
      await q(`UPDATE taxi_ride_request SET status = 'cancelled' WHERE id = $1`, [Number(ride.id)]);
    }
  } finally {
    await cleanupRows(state);
  }
});

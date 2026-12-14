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

test("admin can change a live ride's fare and grant a discount", async () => {
  const state = { userIds: [], rideIds: [] };
  try {
    const customer = await createTaxiUser({
      fullName: "Fare Control Customer",
      phone: makePhone(11),
      role: "user",
    });
    const admin = await createTaxiUser({
      fullName: "Fare Control Admin",
      phone: makePhone(12),
      role: "admin",
    });
    state.userIds.push(customer.id, admin.id);

    const { rideId } = await seedRequestRide(customer.id, "fare-control");
    state.rideIds.push(rideId);

    // While searching: the proposed fare carries the net price.
    const raised = await taxiService.adminChangeRideFare({
      adminUserId: admin.id,
      rideId,
      fareIqd: 20000,
      discountIqd: 3000,
      reasonText: "test",
    });
    assert.equal(raised.previousFareIqd, 15000);
    assert.equal(raised.netFareIqd, 17000);
    assert.equal(raised.ride.proposedFareIqd, 17000);

    // A discount alone applies to the current fare.
    const discounted = await taxiService.adminChangeRideFare({
      adminUserId: admin.id,
      rideId,
      discountIqd: 2000,
    });
    assert.equal(discounted.netFareIqd, 15000);

    const row = await q(
      `SELECT proposed_fare_iqd, admin_discount_iqd, fare_before_admin_change_iqd
       FROM taxi_ride_request WHERE id = $1`,
      [rideId]
    );
    assert.equal(Number(row.rows[0].proposed_fare_iqd), 15000);
    assert.equal(Number(row.rows[0].admin_discount_iqd), 5000);
    assert.equal(Number(row.rows[0].fare_before_admin_change_iqd), 15000);

    const events = await q(
      `SELECT COUNT(*)::int AS n FROM taxi_ride_event
       WHERE ride_request_id = $1 AND event_type = 'admin_fare_changed'`,
      [rideId]
    );
    assert.equal(events.rows[0].n, 2);

    await assert.rejects(
      taxiService.adminChangeRideFare({
        adminUserId: admin.id,
        rideId,
        discountIqd: 999999,
      }),
      (error) => error?.status === 400
    );

    await q(`UPDATE taxi_ride_request SET status = 'completed' WHERE id = $1`, [rideId]);
    await assert.rejects(
      taxiService.adminChangeRideFare({ adminUserId: admin.id, rideId, fareIqd: 1000 }),
      (error) => error?.status === 409
    );

    const active = await taxiService.listRidesForMonitoring({ status: "active", limit: 100 });
    assert.ok(!active.items.some((item) => Number(item.id) === rideId));
    const counters = await taxiService.getTaxiMonitoringCounters();
    assert.ok(Number.isFinite(counters.revenueTodayIqd));
    assert.ok(Number.isFinite(counters.requestedToday));
  } finally {
    await cleanupRows(state);
  }
});

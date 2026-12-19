import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";

import { pool, q } from "../config/db.js";
import * as p from "../modules/parcels/parcels.js";

const created = [];
async function user(role = "user", extra = "") {
  const key = randomUUID().replaceAll("-", "").slice(0, 18);
  const r = await q(
    `INSERT INTO app_user(full_name,phone,pin_hash,block,building_number,apartment,username,role,phone_verified_at${extra ? ",delivery_account_approved" : ""})
     VALUES($2,$1,'x','A','1','1',$1,$3,NOW()${extra ? ",TRUE" : ""}) RETURNING id`,
    [key, `Parcel QA ${created.length + 1}`, role]
  );
  created.push(Number(r.rows[0].id));
  return created.at(-1);
}
const code = (c) => (e) => e.message === c;
const body = (over = {}) => ({
  itemName: "مفاتيح البيت",
  pickupAddress: "بسماية بلوك A1 عمارة 3",
  dropoffAddress: "بسماية بلوك C5 عمارة 12",
  recipientName: "أحمد",
  recipientPhone: "0770 123 4567",
  ...over,
});

test.after(async () => {
  await q(`DELETE FROM parcel_request WHERE customer_user_id=ANY($1::bigint[])`, [created]);
  await q(`DELETE FROM notification WHERE user_id=ANY($1::bigint[])`, [created]).catch(() => {});
  await q(`DELETE FROM app_user WHERE id=ANY($1::bigint[])`, [created]);
  await pool.end();
});

test("input: names, addresses and Iraqi phones are checked and cleaned", () => {
  const v = p.validateParcelInput(body({ pickupPhone: "+964 771 000 1111" }));
  assert.equal(v.recipientPhone, "07701234567");
  assert.equal(v.pickupPhone, "07710001111");
  assert.equal(p.normalizeParcelPhone("7701234567"), "07701234567");
  assert.equal(p.normalizeParcelPhone("123"), null);
  for (const [field, value] of [["itemName", ""], ["pickupAddress", "x"], ["dropoffAddress", ""], ["recipientName", ""], ["recipientPhone", "12"], ["pickupPhone", "55"]]) {
    assert.throws(() => p.validateParcelInput(body({ [field]: value })), (e) => e.message === "VALIDATION_ERROR" && e.details.field === field);
  }
  assert.deepEqual(p.parcelPrice(), { deliveryFee: 1000, serviceFee: 500, total: 1500 });
});

test("a parcel goes pending -> accepted -> picked up -> delivered, with one courier only", async () => {
  const customer = await user();
  const courierA = await user("delivery", "approved");
  const courierB = await user("delivery", "approved");
  const made = await p.createParcel(customer, p.validateParcelInput(body()), "https://x/y.jpg");
  assert.equal(made.status, "pending");
  assert.equal(made.total, 1500);
  assert.equal(made.recipientPhone, "07701234567");

  // Couriers see it open, without phones until it is theirs.
  const board = await p.courierBoard(courierA);
  const open = board.open.find((x) => x.id === made.id);
  assert.ok(open);
  assert.equal(open.recipientPhone, undefined);

  // Two couriers press together: exactly one wins.
  const both = await Promise.allSettled([p.courierStep(courierA, made.id, "accept"), p.courierStep(courierB, made.id, "accept")]);
  assert.equal(both.filter((r) => r.status === "fulfilled").length, 1);
  assert.equal(both.find((r) => r.status === "rejected").reason.message, "PARCEL_ALREADY_TAKEN");
  const winner = both[0].status === "fulfilled" ? courierA : courierB;
  const loser = winner === courierA ? courierB : courierA;

  await assert.rejects(p.courierStep(winner, made.id, "deliver"), code("PARCEL_STEP_INVALID"));
  await assert.rejects(p.courierStep(loser, made.id, "pickup"), code("PARCEL_NOT_FOUND"));
  const mine = (await p.courierBoard(winner)).mine.find((x) => x.id === made.id);
  assert.equal(mine.recipientPhone, "07701234567");
  assert.equal(mine.pickupPhone !== null, true);

  await p.courierStep(winner, made.id, "pickup");
  const done = await p.courierStep(winner, made.id, "deliver");
  assert.equal(done.status, "delivered");
  assert.ok(done.deliveredAt);
  assert.equal((await p.courierHistory(winner))[0].id, made.id);

  const seen = await p.getMyParcel(customer, made.id);
  assert.equal(seen.courier.userId, winner);
  await assert.rejects(p.getMyParcel(courierA, made.id), code("PARCEL_NOT_FOUND"));
  await assert.rejects(p.cancelMyParcel(customer, made.id), code("PARCEL_CANNOT_CANCEL"));
});

test("a customer cancels before anyone accepts, and has at most three open", async () => {
  const customer = await user();
  const other = await user();
  const a = await p.createParcel(customer, p.validateParcelInput(body()));
  await assert.rejects(p.cancelMyParcel(other, a.id), code("PARCEL_NOT_FOUND"));
  const cancelled = await p.cancelMyParcel(customer, a.id, "غيرت رأيي");
  assert.equal(cancelled.status, "cancelled");
  const courier = await user("delivery", "approved");
  await assert.rejects(p.courierStep(courier, a.id, "accept"), code("PARCEL_ALREADY_TAKEN"));
  for (let i = 0; i < 3; i += 1) await p.createParcel(customer, p.validateParcelInput(body()));
  await assert.rejects(p.createParcel(customer, p.validateParcelInput(body())), code("PARCEL_TOO_MANY_OPEN"));
  assert.equal((await p.listMyParcels(customer)).length, 4);
  assert.ok((await p.adminList({ status: "cancelled" })).some((x) => x.id === a.id));
});

test("back office can assign and reassign a pending parcel", async () => {
  const customer = await user();
  const courierA = await user("delivery", "approved");
  const courierB = await user("delivery", "approved");
  const made = await p.createParcel(customer, p.validateParcelInput(body()));
  const assigned = await p.adminAssignParcel(made.id, courierA);
  assert.equal(assigned.status, "accepted");
  assert.equal(assigned.courier.userId, courierA);
  assert.equal(assigned.recipientPhone, "07701234567");
  const reassigned = await p.adminAssignParcel(made.id, courierB);
  assert.equal(reassigned.courier.userId, courierB);
  assert.ok((await p.adminCouriers()).some((x) => x.userId === courierB));
  await p.courierStep(courierB, made.id, "pickup");
  await assert.rejects(
    p.adminAssignParcel(made.id, courierA),
    code("PARCEL_ASSIGNMENT_LOCKED"),
  );
});

test("back office finds a parcel by number, name, phone or address", async () => {
  const customer = await user();
  const mark = randomUUID().slice(0, 8);
  const made = await p.createParcel(customer, p.validateParcelInput(body({ itemName: `حقيبة ${mark}`, recipientPhone: "07799998888" })));
  const ids = async (query) => (await p.adminList(query)).map((x) => x.id);
  assert.deepEqual(await ids({ search: mark }), [made.id]);
  assert.ok((await ids({ search: `#${made.id}` })).includes(made.id));
  assert.ok((await ids({ search: "99998888" })).includes(made.id));
  assert.deepEqual(await ids({ search: mark, status: "delivered" }), []);
  // Wildcards are ordinary characters.
  assert.deepEqual(await ids({ search: `%${mark}` }), []);
});

test("back office parcel routes need the same permissions as shop orders", () => {
  const routes = p.parcelsAdminRouter.stack.filter((layer) => layer.route);
  assert.equal(routes.length, 4);
  for (const { route } of routes) assert.equal(route.stack[0].handle.name, "permissionGuard", route.path);
});

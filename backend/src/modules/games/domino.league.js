/**
 * Weekly league. Weeks start on Saturday in Baghdad. Points come only from
 * public tables; prizes are cosmetic XP.
 */
import { q } from "../../config/db.js";
import { dominoDay } from "./domino.catalog.js";
import { sideOf } from "./domino.logic.js";
import { grantTx, transaction } from "./domino.service.js";

export const LEAGUE_TIERS = Object.freeze({ 1: "برونزي", 2: "فضي", 3: "ذهبي", 4: "أسطورة" });
const TOP_TIER = 4;
const PROMOTE_POINTS = 10;
const PRIZES = [150, 100, 60];
const PAIR_DAILY_LIMIT = 3;
const DAY_MS = 86_400_000;
// Games committing right at midnight still belong to their week.
const SETTLE_DELAY_MS = 120_000;
const ENABLED = `COALESCE(u.is_account_disabled,FALSE)=FALSE AND COALESCE(u.account_deleted,FALSE)=FALSE`;

/** First day (Saturday, YYYY-MM-DD) of the Baghdad week containing [at]. */
export function leagueWeek(at = Date.now()) {
  const day = Date.parse(`${dominoDay(at)}T00:00:00Z`);
  const sinceSaturday = (new Date(day).getUTCDay() + 1) % 7;
  return new Date(day - sinceSaturday * DAY_MS).toISOString().slice(0, 10);
}
export const leagueWeekEnd = (week) => Date.parse(`${week}T00:00:00+03:00`) + 7 * DAY_MS;

const promoted = (total) => Math.ceil(total * 0.2);
export function leagueZone({ rank, total, points, tier }) {
  if (tier < TOP_TIER && points >= PROMOTE_POINTS && rank <= promoted(total)) return "up";
  if (tier > 1 && total >= 5 && rank > total - Math.floor(total * 0.2)) return "down";
  return "stay";
}

/**
 * League points of a finished game by user id. Only someone still there who met
 * a person under the daily pair limit is listed; empty when it is not rated.
 * Whoever played and then left or went idle from round 2 on was still met, so
 * walking away cannot void the winner's points. Runs before any profile is locked.
 */
export async function ratePoints(client, room, seats, state) {
  const points = new Map();
  if (room.visibility !== "public") return points;
  const met = (s) => s.missed_turns < 2 || (state.round >= 2 && state.played?.[s.seat]);
  const people = [
    ...seats.filter((s) => s.user_id && met(s))
      .map((s) => ({ id: Number(s.user_id), side: sideOf(state.mode, s.seat), here: s.missed_turns < 2 })),
    ...(state.leavers || []).map((l) => ({ id: Number(l.id), side: sideOf(state.mode, l.seat), here: false })),
  ].sort((a, b) => a.id - b.id);
  const all = people.flatMap((a, i) => people.slice(i + 1).map((b) => [a, b])).filter(([a, b]) => a.here || b.here);
  if (!all.length) return points;
  // Partners against bots have no human opponent: their own pair is limited.
  const opposing = all.filter(([a, b]) => a.side !== b.side);
  const pairs = opposing.length ? opposing : all;
  const day = dominoDay();
  const a = pairs.map(([x]) => x.id);
  const b = pairs.map(([, y]) => y.id);
  await client.query(
    `INSERT INTO domino_pair_day(day,user_a_id,user_b_id)
     SELECT $1::date,x,y FROM UNNEST($2::bigint[],$3::bigint[]) AS t(x,y)
       JOIN app_user ux ON ux.id=x JOIN app_user uy ON uy.id=y -- a leaver's account may be gone
      ORDER BY x,y
     ON CONFLICT DO NOTHING`,
    [day, a, b]
  );
  const rows = await client.query(
    `SELECT d.user_a_id,d.user_b_id,d.games FROM domino_pair_day d
      JOIN UNNEST($2::bigint[],$3::bigint[]) AS t(x,y) ON d.user_a_id=t.x AND d.user_b_id=t.y
     WHERE d.day=$1::date ORDER BY d.user_a_id,d.user_b_id FOR UPDATE OF d`,
    [day, a, b]
  );
  const fresh = rows.rows.filter((r) => r.games < PAIR_DAILY_LIMIT)
    .map((r) => [Number(r.user_a_id), Number(r.user_b_id)]);
  if (!fresh.length) return points;
  await client.query(
    `UPDATE domino_pair_day d SET games=d.games+1
       FROM UNNEST($2::bigint[],$3::bigint[]) AS t(x,y)
      WHERE d.day=$1::date AND d.user_a_id=t.x AND d.user_b_id=t.y`,
    [day, fresh.map(([x]) => x), fresh.map(([, y]) => y)]
  );
  const win = state.mode === "trio" ? 4 : 3;
  const counted = new Set(fresh.flat());
  for (const p of people) if (p.here && counted.has(p.id)) points.set(p.id, p.side === room.winner_side ? win : 1);
  return points;
}

/** The caller holds the profile row, so `tier` cannot change under it. */
export async function addPoints(client, userId, tier, points) {
  await client.query(
    `INSERT INTO domino_league_week(week,user_id,tier,points,games) VALUES($1::date,$2,$3,$4,1)
     ON CONFLICT (week,user_id) DO UPDATE SET points=domino_league_week.points+EXCLUDED.points,
       games=domino_league_week.games+1,reached_at=NOW()`,
    [leagueWeek(), userId, tier, points]
  );
}

// ---- views

const BOARD = `SELECT w.user_id,w.points,w.reached_at,u.full_name,u.image_url,
    ROW_NUMBER() OVER (ORDER BY w.points DESC,w.reached_at,w.user_id)::int AS rank,
    COUNT(*) OVER ()::int AS total
  FROM domino_league_week w JOIN app_user u ON u.id=w.user_id
 WHERE w.week=$1::date AND w.tier=$2 AND ${ENABLED}`;

async function mine(userId) {
  const r = await q(`SELECT tier,league_last FROM domino_profile WHERE user_id=$1`, [userId]);
  return { tier: r.rows[0]?.tier || 1, last: r.rows[0]?.league_last || null };
}

export async function leagueSummary(userId, now = Date.now()) {
  const week = leagueWeek(now);
  const { tier } = await mine(userId);
  const r = await q(`SELECT points,rank FROM (${BOARD}) t WHERE user_id=$3`, [week, tier, userId]);
  return {
    tier, tierName: LEAGUE_TIERS[tier], points: r.rows[0]?.points || 0, rank: r.rows[0]?.rank ?? null,
    endsInMs: Math.max(0, leagueWeekEnd(week) - now),
  };
}

export async function league(userId, now = Date.now()) {
  const week = leagueWeek(now);
  const { tier, last } = await mine(userId);
  const r = await q(
    `SELECT t.*,p.person FROM (${BOARD}) t LEFT JOIN domino_profile p ON p.user_id=t.user_id
      WHERE t.rank<=50 OR t.user_id=$3 ORDER BY t.rank`,
    [week, tier, userId]
  );
  const me = r.rows.find((x) => Number(x.user_id) === Number(userId));
  const previous = leagueWeek(Date.parse(`${week}T00:00:00+03:00`) - 1000);
  return {
    week,
    endsInMs: Math.max(0, leagueWeekEnd(week) - now),
    tier,
    tierName: LEAGUE_TIERS[tier],
    points: me?.points || 0,
    rank: me?.rank ?? null,
    players: r.rows.filter((x) => x.rank <= 50).map((x) => ({
      rank: x.rank,
      userId: Number(x.user_id),
      name: x.full_name,
      imageUrl: x.image_url || null,
      person: x.person || "shab",
      points: x.points,
      me: x === me,
      zone: leagueZone({ rank: x.rank, total: x.total, points: x.points, tier }),
    })),
    last: last && last.week === previous
      ? { tier: last.tier, rank: last.rank, result: last.result, prizeXp: last.prizeXp }
      : null,
  };
}

// ---- settlement

async function settleWeek(week) {
  return transaction(async (client) => {
    // One instance at a time; the row makes it happen once.
    await client.query(`SELECT pg_advisory_xact_lock(719255)`);
    const first = await client.query(
      `INSERT INTO domino_league_settled(week) VALUES($1::date) ON CONFLICT DO NOTHING RETURNING 1`, [week]);
    if (!first.rows[0]) return 0;
    const r = await client.query(
      `SELECT w.user_id,w.tier,w.points FROM domino_league_week w JOIN app_user u ON u.id=w.user_id
        WHERE w.week=$1::date AND ${ENABLED}
        ORDER BY w.tier,w.points DESC,w.reached_at,w.user_id`,
      [week]
    );
    const outcome = [];
    for (let tier = 1; tier <= TOP_TIER; tier += 1) {
      const rows = r.rows.filter((x) => x.tier === tier);
      rows.forEach((x, i) => outcome.push({
        userId: Number(x.user_id), tier, rank: i + 1, prizeXp: PRIZES[i] || 0,
        result: leagueZone({ rank: i + 1, total: rows.length, points: x.points, tier }),
      }));
    }
    outcome.sort((a, b) => a.userId - b.userId);
    for (const o of outcome) {
      const next = o.tier + (o.result === "up" ? 1 : o.result === "down" ? -1 : 0);
      await grantTx(client, o.userId, o.prizeXp, (stats) => ({
        ...stats, bestTier: Math.max(stats.bestTier || 1, next),
      }));
      await client.query(
        `UPDATE domino_profile SET tier=$2,league_last=$3::jsonb WHERE user_id=$1`,
        [o.userId, next, JSON.stringify({ week, tier: o.tier, rank: o.rank, result: o.result, prizeXp: o.prizeXp })]
      );
      // They may already have played in the new week.
      await client.query(`UPDATE domino_league_week SET tier=$2 WHERE user_id=$1 AND week>$3::date`, [
        o.userId, next, week,
      ]);
    }
    return outcome.length;
  });
}

/** Settles every finished week, oldest first. */
export async function settleLeague(now = Date.now()) {
  const open = await q(
    `SELECT DISTINCT to_char(w.week,'YYYY-MM-DD') AS week FROM domino_league_week w
      WHERE w.week < $1::date AND NOT EXISTS (SELECT 1 FROM domino_league_settled s WHERE s.week=w.week)
      ORDER BY 1`,
    [leagueWeek(now - SETTLE_DELAY_MS)]
  );
  let settled = 0;
  for (const { week } of open.rows) settled += await settleWeek(week);
  await q(`DELETE FROM domino_league_week WHERE week < $1::date - 56`, [leagueWeek(now)]);
  await q(`DELETE FROM domino_pair_day WHERE day < $1::date - 2`, [dominoDay(now)]);
  return settled;
}

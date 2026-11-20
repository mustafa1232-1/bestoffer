import { pool, q } from "../../config/db.js";
import { buildOpenMarketSearchQuery } from "./open-market.catalog.js";

const mapped = `
  l.id, l.seller_user_id AS "sellerUserId", l.category_code AS category,
  l.subcategory_code AS subcategory, l.brand_code AS brand, l.attributes,
  l.listing_kind AS "listingKind",
  l.title, l.description, l.condition, l.usage_duration AS "usageDuration", l.price_iqd AS "priceIqd",
  l.negotiable, l.location_label AS "locationLabel", l.status,
  l.phone, l.whatsapp_phone AS "whatsappPhone",
  l.promoted_until AS "promotedUntil", l.view_count AS "viewCount",
  l.inquiry_count AS "inquiryCount", l.created_at AS "createdAt",
  u.full_name AS "sellerName", u.image_url AS "sellerImageUrl",
  COALESCE((SELECT json_agg(m.image_url ORDER BY m.sort_order, m.id)
    FROM open_market_listing_media m WHERE m.listing_id=l.id), '[]'::json) AS images`;

export async function listListings({ viewerUserId, category, subcategory, brand, search, sort, limit, offset }) {
  const params = [viewerUserId || null];
  const where = [`l.status='active'`];
  if (category) { params.push(category); where.push(`l.category_code=$${params.length}`); }
  if (subcategory) { params.push(subcategory); where.push(`l.subcategory_code=$${params.length}`); }
  if (brand) { params.push(brand); where.push(`l.brand_code=$${params.length}`); }
  if (search) {
    params.push(buildOpenMarketSearchQuery(search));
    where.push(`to_tsvector('simple', COALESCE(l.title,'') || ' ' || COALESCE(l.description,'') || ' ' || COALESCE(l.brand_code,'') || ' ' || COALESCE(l.subcategory_code,'') || ' ' || COALESCE(l.search_text,'')) @@ plainto_tsquery('simple',$${params.length})`);
  }
  const order = sort === "latest" ? `l.created_at DESC, l.id DESC`
    : sort === "price_low" ? `l.price_iqd ASC, l.id DESC`
    : sort === "price_high" ? `l.price_iqd DESC, l.id DESC`
    : `(l.promoted_until > NOW()) DESC, COALESCE(a.score,0) DESC, l.created_at DESC, l.id DESC`;
  params.push(limit, offset);
  const result = await q(
    `WITH affinity AS (
       SELECT category_code, COUNT(*)::int AS score FROM open_market_event
       WHERE user_id=$1 AND created_at > NOW()-INTERVAL '90 days'
       GROUP BY category_code
     )
     SELECT ${mapped}, (f.user_id IS NOT NULL) AS "isFavorite",
            (l.promoted_until > NOW()) AS "isPromoted"
     FROM open_market_listing l JOIN app_user u ON u.id=l.seller_user_id
     LEFT JOIN affinity a ON a.category_code=l.category_code
     LEFT JOIN open_market_favorite f ON f.listing_id=l.id AND f.user_id=$1
     WHERE ${where.join(" AND ")}
     ORDER BY ${order} LIMIT $${params.length - 1} OFFSET $${params.length}`,
    params,
  );
  return result.rows;
}

export async function getListing(id, viewerUserId = null) {
  const result = await q(
    `SELECT ${mapped}, (f.user_id IS NOT NULL) AS "isFavorite",
            (l.promoted_until > NOW()) AS "isPromoted"
     FROM open_market_listing l JOIN app_user u ON u.id=l.seller_user_id
     LEFT JOIN open_market_favorite f ON f.listing_id=l.id AND f.user_id=$2
     WHERE l.id=$1 LIMIT 1`, [Number(id), viewerUserId || null]);
  return result.rows[0] || null;
}

export async function getContactListing(id) {
  const result = await q(
    `SELECT l.id,l.seller_user_id AS "sellerUserId",l.category_code AS category,
            l.title,l.status,l.phone,l.whatsapp_phone AS "whatsappPhone",
            u.full_name AS "sellerName"
     FROM open_market_listing l JOIN app_user u ON u.id=l.seller_user_id
     WHERE l.id=$1 LIMIT 1`,
    [Number(id)],
  );
  return result.rows[0] || null;
}

export async function createListing(userId, dto, media) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const result = await client.query(
      `INSERT INTO open_market_listing
       (seller_user_id,category_code,subcategory_code,brand_code,attributes,search_text,listing_kind,title,description,condition,usage_duration,price_iqd,negotiable,location_label,phone,whatsapp_phone)
       VALUES ($1,$2,$3,$4,$5::jsonb,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16) RETURNING id`,
      [userId,dto.category,dto.subcategory,dto.brand,JSON.stringify(dto.attributes || {}),Object.entries(dto.attributes || {}).flat().join(" "),dto.listingKind,dto.title,dto.description,dto.condition,dto.usageDuration,dto.priceIqd,dto.negotiable,dto.locationLabel,dto.phone,dto.whatsappPhone]);
    const id = result.rows[0].id;
    for (let i=0;i<media.length;i+=1) await client.query(
      `INSERT INTO open_market_listing_media(listing_id,image_url,sort_order) VALUES($1,$2,$3)`,[id,media[i],i]);
    await client.query("COMMIT");
    return getListing(id, userId);
  } catch (error) { await client.query("ROLLBACK"); throw error; }
  finally { client.release(); }
}

export async function updateListing(userId, listingId, dto, media) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const result = await client.query(
      `UPDATE open_market_listing SET category_code=$3,subcategory_code=$4,brand_code=$5,
       attributes=$6::jsonb,search_text=$7,listing_kind=$8,title=$9,description=$10,
       condition=$11,usage_duration=$12,price_iqd=$13,negotiable=$14,location_label=$15,
       phone=$16,whatsapp_phone=$17,updated_at=NOW()
       WHERE id=$1 AND seller_user_id=$2 AND status<>'removed' RETURNING id`,
      [listingId,userId,dto.category,dto.subcategory,dto.brand,JSON.stringify(dto.attributes || {}),Object.entries(dto.attributes || {}).flat().join(" "),dto.listingKind,dto.title,dto.description,dto.condition,dto.usageDuration,dto.priceIqd,dto.negotiable,dto.locationLabel,dto.phone,dto.whatsappPhone],
    );
    if (!result.rowCount) { await client.query("ROLLBACK"); return null; }
    if (media.length) {
      await client.query(`DELETE FROM open_market_listing_media WHERE listing_id=$1`, [listingId]);
      for (let i=0;i<media.length;i+=1) await client.query(
        `INSERT INTO open_market_listing_media(listing_id,image_url,sort_order) VALUES($1,$2,$3)`,[listingId,media[i],i]);
    }
    await client.query("COMMIT");
    return getListing(listingId, userId);
  } catch (error) { await client.query("ROLLBACK"); throw error; }
  finally { client.release(); }
}

export async function listMine(userId) {
  const result = await q(`SELECT ${mapped}, FALSE AS "isFavorite", (l.promoted_until>NOW()) AS "isPromoted"
    FROM open_market_listing l JOIN app_user u ON u.id=l.seller_user_id
    WHERE l.seller_user_id=$1 AND l.status<>'removed' ORDER BY l.created_at DESC`,[userId]);
  return result.rows;
}

export async function setFavorite(userId, listingId, favorite) {
  if (favorite) await q(`INSERT INTO open_market_favorite(user_id,listing_id) VALUES($1,$2) ON CONFLICT DO NOTHING`,[userId,listingId]);
  else await q(`DELETE FROM open_market_favorite WHERE user_id=$1 AND listing_id=$2`,[userId,listingId]);
}

export async function recordEvent({ userId, listingId, category, eventType, searchText }) {
  await q(`INSERT INTO open_market_event(user_id,listing_id,category_code,event_type,search_text) VALUES($1,$2,$3,$4,$5)`,
    [userId || null, listingId || null, category || null, eventType, searchText || null]);
}

export async function recordInquiry(userId, listingId, channel) {
  const result = await q(
    `UPDATE open_market_listing SET inquiry_count=inquiry_count+1,
      first_inquiry_at=COALESCE(first_inquiry_at,NOW()),
      next_followup_at=COALESCE(next_followup_at,NOW()+INTERVAL '1 hour'), updated_at=NOW()
     WHERE id=$1 AND status='active' RETURNING seller_user_id,category_code,title`,[listingId]);
  if (!result.rowCount) return null;
  await recordEvent({userId,listingId,category:result.rows[0].category_code,eventType:channel});
  return result.rows[0];
}

export async function updateStatus(userId, listingId, status) {
  const result = await q(`UPDATE open_market_listing SET status=$3,updated_at=NOW()
    WHERE id=$1 AND seller_user_id=$2 RETURNING id`,[listingId,userId,status]);
  return result.rowCount > 0;
}

export async function createPromotionRequest(userId, listingId, dto) {
  const result = await q(`INSERT INTO open_market_promotion_request(listing_id,requester_user_id,requested_days,note)
    SELECT id,$1,$3,$4 FROM open_market_listing WHERE id=$2 AND seller_user_id=$1
    RETURNING id,listing_id AS "listingId",requested_days AS "requestedDays",status,created_at AS "createdAt"`,
    [userId,listingId,dto.requestedDays,dto.note]);
  return result.rows[0] || null;
}

export async function listPromotionRequests(status="pending") {
  const result = await q(`SELECT r.id,r.listing_id AS "listingId",r.requester_user_id AS "requesterUserId",
    r.requested_days AS "requestedDays",r.note,r.status,r.created_at AS "createdAt",
    l.title,l.price_iqd AS "priceIqd",u.full_name AS "sellerName",u.phone
    FROM open_market_promotion_request r JOIN open_market_listing l ON l.id=r.listing_id
    JOIN app_user u ON u.id=r.requester_user_id WHERE r.status=$1 ORDER BY r.created_at ASC LIMIT 200`,[status]);
  return result.rows;
}

export async function listAdminListings({ status = null, search = null, limit = 100, offset = 0 } = {}) {
  const params = [];
  const where = [];
  if (status && ["active", "sold", "paused", "removed"].includes(status)) {
    params.push(status);
    where.push(`l.status=$${params.length}`);
  }
  if (search) {
    params.push(`%${String(search).trim()}%`);
    where.push(`(l.title ILIKE $${params.length} OR u.full_name ILIKE $${params.length} OR u.phone ILIKE $${params.length})`);
  }
  params.push(Math.min(Math.max(Number(limit) || 100, 1), 200));
  params.push(Math.max(Number(offset) || 0, 0));
  const result = await q(
    `SELECT ${mapped}, u.phone AS "sellerPhone",
            (l.promoted_until > NOW()) AS "isPromoted",
            (SELECT COUNT(*)::int FROM open_market_event e WHERE e.listing_id=l.id) AS "eventsCount"
     FROM open_market_listing l JOIN app_user u ON u.id=l.seller_user_id
     ${where.length ? `WHERE ${where.join(" AND ")}` : ""}
     ORDER BY l.created_at DESC, l.id DESC
     LIMIT $${params.length - 1} OFFSET $${params.length}`,
    params,
  );
  return result.rows;
}

export async function listAdminInteractions({ listingId = null, limit = 200, offset = 0 } = {}) {
  const params = [];
  const where = [];
  if (Number(listingId) > 0) {
    params.push(Number(listingId));
    where.push(`e.listing_id=$${params.length}`);
  }
  params.push(Math.min(Math.max(Number(limit) || 200, 1), 500));
  params.push(Math.max(Number(offset) || 0, 0));
  const result = await q(
    `SELECT e.id,e.listing_id AS "listingId",e.event_type AS channel,e.search_text AS "searchText",
            e.created_at AS "createdAt",e.user_id AS "buyerUserId",
            l.title,u.full_name AS "buyerName",u.phone AS "buyerPhone",
            l.seller_user_id AS "sellerUserId",seller.full_name AS "sellerName"
     FROM open_market_event e
     LEFT JOIN open_market_listing l ON l.id=e.listing_id
     LEFT JOIN app_user u ON u.id=e.user_id
     LEFT JOIN app_user seller ON seller.id=l.seller_user_id
     ${where.length ? `WHERE ${where.join(" AND ")}` : ""}
     ORDER BY e.created_at DESC,e.id DESC
     LIMIT $${params.length - 1} OFFSET $${params.length}`,
    params,
  );
  return result.rows;
}

export async function adminUpdateListingStatus(listingId, status) {
  const result = await q(
    `UPDATE open_market_listing SET status=$2,updated_at=NOW() WHERE id=$1 RETURNING id,status`,
    [Number(listingId), status],
  );
  return result.rows[0] || null;
}

export async function reviewPromotion(requestId, actorId, action, days) {
  const client = await pool.connect();
  try {
    await client.query("BEGIN");
    const result = await client.query(`UPDATE open_market_promotion_request SET status=$3,reviewed_by=$2,reviewed_at=NOW(),updated_at=NOW()
      WHERE id=$1 AND status='pending' RETURNING listing_id,requester_user_id`,[requestId,actorId,action === "approve" ? "approved":"rejected"]);
    if (!result.rowCount) { await client.query("ROLLBACK"); return null; }
    if (action === "approve") await client.query(`UPDATE open_market_listing SET promoted_until=GREATEST(COALESCE(promoted_until,NOW()),NOW())+($2||' days')::interval,updated_at=NOW() WHERE id=$1`,[result.rows[0].listing_id,days]);
    await client.query("COMMIT"); return result.rows[0];
  } catch(error){await client.query("ROLLBACK");throw error;} finally{client.release();}
}

export async function claimDueFollowups(limit=200) {
  const result = await q(`UPDATE open_market_listing SET next_followup_at=NOW()+INTERVAL '1 day',updated_at=NOW()
    WHERE id IN (SELECT id FROM open_market_listing WHERE status='active' AND next_followup_at<=NOW() ORDER BY next_followup_at LIMIT $1 FOR UPDATE SKIP LOCKED)
    RETURNING id,seller_user_id,title`,[limit]);
  return result.rows;
}

export async function listSuperAdminIds() {
  const result = await q(
    `SELECT id FROM app_user
     WHERE COALESCE(is_super_admin,FALSE)=TRUE
       AND COALESCE(is_account_disabled,FALSE)=FALSE
     ORDER BY id ASC LIMIT 20`,
  );
  return result.rows.map((row) => Number(row.id)).filter((id) => id > 0);
}

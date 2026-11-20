import { AppError } from "../../shared/utils/errors.js";
import { createManyNotifications, createNotification } from "../notifications/notifications.repo.js";
import { listBackofficeNotificationUserIds } from "../admin/admin-notification-recipients.js";
import * as repo from "./open-market.repo.js";

async function notifyAdmins(payload) {
  const ids = await listBackofficeNotificationUserIds({ limit: 500 });
  if (!ids.length) return;
  await createManyNotifications(ids.map((userId) => ({ userId, ...payload })));
}

async function notifySuperAdmins(payload) {
  const ids = await repo.listSuperAdminIds();
  if (!ids.length) return;
  await createManyNotifications(ids.map((userId) => ({ userId, ...payload })));
}

export async function listListings(query, viewerUserId) {
  if (query.search && viewerUserId) await repo.recordEvent({ userId: viewerUserId, category: query.category, eventType: "search", searchText: query.search });
  return { listings: await repo.listListings({ ...query, viewerUserId }), limit: query.limit, offset: query.offset };
}

export async function getListing(id, viewerUserId) {
  const listing = await repo.getListing(id, viewerUserId);
  if (!listing || listing.status === "removed") throw new AppError("OPEN_MARKET_LISTING_NOT_FOUND", { status: 404 });
  if (viewerUserId && Number(viewerUserId) !== Number(listing.sellerUserId)) {
    await repo.recordEvent({ userId: viewerUserId, listingId: listing.id, category: listing.category, eventType: "view" });
  }
  return listing;
}

export async function createListing(userId, dto, media) {
  if (!media.length) throw new AppError("OPEN_MARKET_IMAGE_REQUIRED", { status: 422 });
  return repo.createListing(userId, dto, media);
}

export async function updateListing(userId, listingId, dto, media) {
  const listing = await repo.updateListing(userId, listingId, dto, media);
  if (!listing) throw new AppError("OPEN_MARKET_LISTING_NOT_FOUND", { status: 404 });
  return listing;
}

export async function contact(userId, listingId, channel) {
  const listing = await repo.getContactListing(listingId);
  if (!listing || listing.status !== "active") throw new AppError("OPEN_MARKET_LISTING_NOT_FOUND", { status: 404 });
  if (Number(listing.sellerUserId) === Number(userId)) throw new AppError("OPEN_MARKET_OWN_LISTING_CONTACT", { status: 409 });
  const updated = await repo.recordInquiry(userId, listingId, channel);
  if (!updated) throw new AppError("OPEN_MARKET_LISTING_NOT_FOUND", { status: 404 });
  await Promise.all([
    createNotification({
      userId: Number(listing.sellerUserId), type: "open_market.inquiry", title: "Ø§Ù‡ØªÙ…Ø§Ù… Ø¬Ø¯ÙŠØ¯ Ø¨Ø¥Ø¹Ù„Ø§Ù†Ùƒ",
      body: `Ø¨Ø¯Ø£ Ø£Ø­Ø¯ Ø§Ù„Ù…Ø³ØªØ®Ø¯Ù…ÙŠÙ† Ø§Ù„Ø³Ø¤Ø§Ù„ Ø¹Ù† ${listing.title}.`,
      payload: { target: "open_market_listing", entityId: Number(listingId), listingId: Number(listingId), requiresAction: false },
    }),
    notifySuperAdmins({
      type: "open_market.inquiry", title: "Ø¨Ø¯Ø£ Ø§Ù„Ø³Ø¤Ø§Ù„ Ø¹Ù† Ù…Ù†ØªØ¬",
      body: `Ø¨Ø¯Ø£ Ø§Ù„Ø³Ø¤Ø§Ù„ Ø¹Ù† Ø¥Ø¹Ù„Ø§Ù†: ${listing.title}`,
      payload: { target: "admin_open_market_listing", entityId: Number(listingId), listingId: Number(listingId), buyerUserId: Number(userId), requiresAction: false },
    }),
  ]);
  return { ok: true, sellerUserId: listing.sellerUserId, sellerName: listing.sellerName, phone: listing.phone, whatsappPhone: listing.whatsappPhone };
}

export async function requestPromotion(userId, listingId, dto) {
  let request;
  try {
    request = await repo.createPromotionRequest(userId, listingId, dto);
  } catch (error) {
    if (error?.code === "23505") {
      throw new AppError("OPEN_MARKET_PROMOTION_ALREADY_PENDING", { status: 409 });
    }
    throw error;
  }
  if (!request) throw new AppError("OPEN_MARKET_LISTING_NOT_FOUND", { status: 404 });
  const listing = await repo.getListing(listingId, userId);
  await notifyAdmins({
    type: "open_market.promotion_requested", title: "Ø·Ù„Ø¨ ØªØ±Ù‚ÙŠØ© Ø¥Ø¹Ù„Ø§Ù†",
    body: `${listing?.sellerName || "Ù…Ø³ØªØ®Ø¯"} Ø·Ù„Ø¨ ØªØ±Ù‚ÙŠØ© ${listing?.title || "Ø¥Ø¹Ù„Ø§Ù†"}.`,
    payload: { target: "admin_open_market_promotion", entityId: Number(listingId), requestId: request.id, listingId: Number(listingId), sellerUserId: Number(userId), requiresAction: true },
  });
  return request;
}

export async function reviewPromotion(requestId, actorId, dto) {
  const result = await repo.reviewPromotion(requestId, actorId, dto.action, dto.days);
  if (!result) throw new AppError("OPEN_MARKET_PROMOTION_NOT_FOUND", { status: 404 });
  await createNotification({
    userId: Number(result.requester_user_id), type: `open_market.promotion_${dto.action}d`,
    title: dto.action === "approve" ? "ØªÙ…Øª ØªØ±Ù‚ÙŠØ© Ø¥Ø¹Ù„Ø§Ù†Ùƒ" : "Ù„Ù… ØªØªÙ… Ø§Ù„Ù…ÙˆØ§ÙÙ‚Ø© Ø¹Ù„Ù‰ Ø§Ù„ØªØ±Ù‚ÙŠØ©",
    body: dto.action === "approve" ? `Ø³ÙŠØ¸Ù‡Ø± Ø¥Ø¹Ù„Ø§Ù†Ùƒ ÙÙŠ Ø§Ù„Ù…Ù‚Ø¯Ù…Ø© Ù„Ù…Ø¯Ø© ${dto.days} Ø£ÙŠØ§Ù….` : "ÙŠÙ…ÙƒÙ†Ùƒ Ø§Ù„ØªÙˆØ§ØµÙ„ Ù…Ø¹ Ø§Ù„Ø¯Ø¹Ù… Ù„Ù…Ø¹Ø±ÙØ© Ø§Ù„ØªÙØ§ØµÙŠÙ„.",
    payload: { target: "open_market_listing", entityId: Number(result.listing_id), listingId: Number(result.listing_id) },
  });
  return result;
}

let worker = null;
export function startOpenMarketFollowupWorker() {
  if (worker) return;
  const tick = async () => {
    try {
      const due = await repo.claimDueFollowups();
      if (due.length) await createManyNotifications(due.map((item) => ({
        userId: Number(item.seller_user_id), type: "open_market.sale_followup", title: "Ù‡Ù„ ØªÙ… Ø¨ÙŠØ¹ ØºØ±Ø¶ÙƒØŸ",
        body: `Ø­Ø¯Ù‘Ø« Ø­Ø§Ù„Ø© ${item.title}ØŒ Ø£Ùˆ Ø§Ø·Ù„Ø¨ ØªØ±Ù‚ÙŠØªÙ‡ Ù„ÙŠØµÙ„ Ø¥Ù„Ù‰ Ù…Ø´ØªØ±ÙŠÙ† Ø£ÙƒØ«Ø±.`,
        payload: { target: "open_market_listing", entityId: Number(item.id), listingId: Number(item.id), showPromotion: true },
      })));
    } catch (error) { console.warn("[open-market] follow-up tick failed", error?.message || error); }
  };
  void tick();
  worker = setInterval(() => void tick(), 60 * 60 * 1000);
  worker.unref?.();
}

export function stopOpenMarketFollowupWorker() { if (worker) clearInterval(worker); worker = null; }

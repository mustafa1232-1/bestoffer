/**
 * Customer catalog search (search products across every store from the
 * market/home screen). Ranking happens in the in-memory index; this layer
 * enriches the returned page exactly like the store catalog does:
 *   - active merchant offer pricing (offers loaded with the index, applied
 *     with buildCatalogOfferOverlay like listMerchantProducts);
 *   - free-delivery campaign (mapSearchProductResultRow);
 *   - rich variants/media (loadProductRichCatalogByIds).
 */
import * as searchIndex from "./search.index.js";
import { buildCatalogOfferOverlay } from "../owner/merchant-offers.logic.js";
import { loadProductRichCatalogByIds } from "../products/products.repo.js";
import { mapSearchProductResultRow } from "../commerce/commerce.repo.js";

function roundPercent(value) {
  return Math.round(value * 100) / 100;
}

/** Builds the public item JSON for one indexed product. */
export function toSearchItem(doc, { rich = null, offer = null, score = null } = {}) {
  const price = Number(doc.price) || 0;
  const overlay = offer ? buildCatalogOfferOverlay({ price }, offer) : null;
  // Same precedence as the store catalog: an active offer replaces the
  // product's own discounted_price / offer_label.
  const discountedPrice = overlay ? overlay.discounted_price : doc.baseDiscountedPrice;
  const hasDiscount = discountedPrice != null && discountedPrice < price;
  const finalPrice = hasDiscount ? Number(discountedPrice) : price;
  const offerLabel = overlay ? overlay.offer_label : doc.baseOfferLabel;

  const mapped = mapSearchProductResultRow(
    {
      product_id: doc.id,
      product_category_id: doc.categoryId,
      category_name: doc.categoryName,
      category_sort_order: null,
      product_name: doc.name,
      product_description: doc.description,
      product_image_url: doc.imageUrl,
      base_price: price,
      discounted_price: discountedPrice == null ? null : Number(discountedPrice),
      final_price: finalPrice,
      discount_percent:
        hasDiscount && price > 0 ? roundPercent(((price - finalPrice) / price) * 100) : 0,
      is_available: true,
      track_stock: doc.trackStock,
      stock_mode: doc.stockMode,
      inventory_quantity: doc.stockQuantity,
      free_delivery: doc.freeDelivery,
      offer_label: offerLabel,
      merchant_id: doc.merchantId,
      merchant_name: doc.merchant.name,
      merchant_type: doc.merchant.type,
      merchant_activity_type: doc.merchant.activityType,
      merchant_image_url: doc.merchant.imageUrl,
      // Sales volume stays private on this public endpoint (ranking only).
      orders_count: null,
    },
    rich
  );

  const item = {
    ...mapped,
    isAvailable: true,
    hasVariants: rich ? rich.hasVariants === true : doc.hasVariants,
    merchant: {
      id: doc.merchant.id,
      name: doc.merchant.name,
      type: doc.merchant.type,
      activityType: doc.merchant.activityType || doc.merchant.type,
      imageUrl: doc.merchant.imageUrl,
      logoUrl: doc.merchant.logoUrl,
      isOpen: doc.merchant.isOpen,
      nextOpenAt: doc.merchant.nextOpenAt,
      supportsPharmacyWorkflow: doc.merchant.supportsPharmacyWorkflow,
      displayPriority: doc.merchant.displayPriority,
    },
    stats: { ordersCount: null },
    merchantName: doc.merchant.name,
    merchantId: doc.merchant.id,
    activityType: doc.merchant.activityType || doc.merchant.type,
    requiresPrescription: doc.requiresPrescription,
    requiresReview: doc.requiresReview,
    supportsPharmacyWorkflow: doc.merchant.supportsPharmacyWorkflow,
    isOpen: doc.merchant.isOpen,
    score,
  };
  if (overlay) {
    item.activeOfferId = overlay.active_offer_id;
    item.activeOfferType = overlay.active_offer_type;
    item.activeOfferTitle = overlay.active_offer_title;
    item.activeOfferDiscountValue = overlay.active_offer_discount_value;
    item.activeOfferBuyQuantity = overlay.active_offer_buy_quantity;
    item.activeOfferGetQuantity = overlay.active_offer_get_quantity;
  }
  return item;
}

export const LOOKUP_MAX_IDS = 60;

/**
 * Current price/availability for products already in a customer's cart, so
 * the cart reflects price changes and sold-out items before checkout.
 */
export async function lookupCatalogProducts(ids = []) {
  const unique = [...new Set(ids.map(Number))]
    .filter((id) => Number.isInteger(id) && id > 0)
    .slice(0, LOOKUP_MAX_IDS);
  if (!unique.length) return { items: [], unavailableIds: [] };
  const { found, missingIds } = await searchIndex.lookupDocs(unique);
  return {
    // A weighed product (كيلو / نص كيلو) in the cart without its option came
    // from a recipe, priced at the recipe's option; the product's own price
    // would wrongly reprice it, so only sold-out status is reported for it.
    items: found
      .filter((doc) => doc.hasVariants !== true)
      .map((doc) => toSearchItem(doc, { offer: doc.activeOffer || null })),
    unavailableIds: missingIds,
  };
}

export async function suggestCatalog(query, opts = {}) {
  return searchIndex.suggest(query, opts);
}

export async function searchCatalogProducts(query, opts = {}) {
  const result = await searchIndex.search(query, opts);
  const docs = result.hits.map((hit) => hit.doc);
  let richMap = new Map();
  if (docs.length) {
    richMap = await loadProductRichCatalogByIds(docs.map((doc) => doc.id));
  }
  return {
    query: result.query,
    correctedQuery: result.correctedQuery,
    didYouMean: result.didYouMean,
    stores: result.stores,
    items: result.hits.map(({ doc, score }) =>
      toSearchItem(doc, {
        rich: richMap.get(Number(doc.id)) || null,
        // Offers are loaded with the index (at most ~45s old); checkout
        // re-prices authoritatively. Avoids one offer query per merchant
        // on every search page.
        offer: doc.activeOffer || null,
        score,
      })
    ),
    pagination: result.pagination,
  };
}

import { buildUploadedFileUrl } from "../../shared/utils/upload.js";
import * as service from "./open-market.service.js";
import * as repo from "./open-market.repo.js";
import { validateAdminPromotion, validateContact, validateCreate, validateUpdate, validateList, validatePromotion, validateStatus, openMarketCategories } from "./open-market.validators.js";
import { OPEN_MARKET_CATALOG } from "./open-market.catalog.js";

function invalid(res, v) { return res.status(400).json({ message: "VALIDATION_ERROR", fields: v.errors }); }
function media(req) { return (Array.isArray(req.files) ? req.files : []).map((f) => buildUploadedFileUrl(req,f)).filter(Boolean); }
const adminIdentifierFields = ["id", "listingId", "sellerUserId", "buyerUserId", "requesterUserId"];
function adminCompatibleRows(rows) {
  return (Array.isArray(rows) ? rows : []).map((source) => {
    const row = { ...source };
    for (const field of adminIdentifierFields) {
      const value = row[field];
      if (typeof value !== "string" || !/^[1-9]\d*$/.test(value)) continue;
      const parsed = Number(value);
      if (Number.isSafeInteger(parsed)) row[field] = parsed;
    }
    return row;
  });
}

export function categories(_req,res){res.json({categories:openMarketCategories,catalog:OPEN_MARKET_CATALOG});}
export async function list(req,res,next){try{const v=validateList(req.query);if(!v.ok)return invalid(res,v);res.json(await service.listListings(v.value,req.userId));}catch(e){next(e);}}
export async function detail(req,res,next){try{res.json({listing:await service.getListing(req.params.listingId,req.userId)});}catch(e){next(e);}}
export async function create(req,res,next){try{const v=validateCreate(req.body);if(!v.ok)return invalid(res,v);res.status(201).json({listing:await service.createListing(req.userId,v.value,media(req))});}catch(e){next(e);}}
export async function update(req,res,next){try{const v=validateUpdate(req.body);if(!v.ok)return invalid(res,v);res.json({listing:await service.updateListing(req.userId,req.params.listingId,v.value,media(req))});}catch(e){next(e);}}
export async function mine(req,res,next){try{res.json({listings:await repo.listMine(req.userId)});}catch(e){next(e);}}
export async function favorite(req,res,next){try{await repo.setFavorite(req.userId,req.params.listingId,req.body?.favorite===true);res.json({ok:true});}catch(e){next(e);}}
export async function contact(req,res,next){try{const v=validateContact(req.body);if(!v.ok)return invalid(res,v);res.json(await service.contact(req.userId,req.params.listingId,v.value.channel));}catch(e){next(e);}}
export async function status(req,res,next){try{const v=validateStatus(req.body);if(!v.ok)return invalid(res,v);const ok=await repo.updateStatus(req.userId,req.params.listingId,v.value.status);res.status(ok?200:404).json(ok?{ok:true}:{message:"OPEN_MARKET_LISTING_NOT_FOUND"});}catch(e){next(e);}}
export async function promote(req,res,next){try{const v=validatePromotion(req.body);if(!v.ok)return invalid(res,v);res.status(201).json({request:await service.requestPromotion(req.userId,req.params.listingId,v.value)});}catch(e){next(e);}}
export async function adminRequests(req,res,next){try{res.json({requests:adminCompatibleRows(await repo.listPromotionRequests(String(req.query.status||"pending")))});}catch(e){next(e);}}
export async function adminReview(req,res,next){try{const v=validateAdminPromotion(req.body);if(!v.ok)return invalid(res,v);res.json({request:await service.reviewPromotion(req.params.requestId,req.userId,v.value)});}catch(e){next(e);}}
export async function adminListings(req,res,next){try{res.json({listings:adminCompatibleRows(await repo.listAdminListings(req.query))});}catch(e){next(e);}}
export async function adminInteractions(req,res,next){try{res.json({interactions:adminCompatibleRows(await repo.listAdminInteractions(req.query))});}catch(e){next(e);}}
export async function adminListingStatus(req,res,next){try{const status=String(req.body?.status||"").trim();if(!["active","sold","paused","removed"].includes(status))return res.status(400).json({message:"VALIDATION_ERROR",fields:["status"]});const listing=await repo.adminUpdateListingStatus(req.params.listingId,status);res.status(listing?200:404).json(listing?{listing}:{message:"OPEN_MARKET_LISTING_NOT_FOUND"});}catch(e){next(e);}}

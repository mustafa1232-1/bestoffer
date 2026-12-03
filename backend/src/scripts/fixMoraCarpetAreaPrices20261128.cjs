// One-off, reviewed catalog correction. Dry run unless --apply --allow-production.
// Prices become full-piece prices; this is not a global inference from product text.
const assert = require('node:assert/strict');
const MARKER = 'mora-area-price-20261128-v1';
const EXPECTED_RATES = new Map([
  [3789,10000],[3790,10000],[3791,10000],[3794,10000],[3797,10000],
  [3798,10000],[3799,10000],[3800,10000],[3801,10000],[3802,10000],
  [3803,10000],[3809,7500],[3813,8500],[3814,13000],[3815,8500],
  [3816,8500],[3817,12000],[3818,7500],[3819,15000],[3820,13000],
  [3821,7500],[3822,8500],[3823,13000],[3824,15000],[3825,10000],
  [3826,9000],[3827,15000],[3828,15000],[3829,7500],[3830,8500],
  [3831,13000],[3832,9000],[3833,8500],[3834,7500],
]);
function digits(text) {
  return String(text || '').replace(/[٠-٩]/g,x=>String(x.charCodeAt(0)-1632))
    .replace(/[۰-۹]/g,x=>String(x.charCodeAt(0)-1776)).replace(/٫/g,'.');
}
function parseDimensions(text) {
  const matches=[...digits(text).matchAll(/(\d+(?:\.\d+)?)\s*[xX×*]\s*(\d+(?:\.\d+)?)/g)];
  if(matches.length!==1)return null;
  const width=Number(matches[0][1]),length=Number(matches[0][2]);
  if(width<=0||length<=0||width>20||length>30)return null;
  return {width,length,area:Math.round(width*length*10000)/10000};
}
function buildPlan(p,groups,options,variants,expectedRate) {
  assert.equal(Number(p.merchant_id),16,'Wrong merchant');
  const marked=p.metadata_json?.areaPriceCorrection;
  if(marked?.id===MARKER) {
    assert.equal(Number(p.price),marked.fullPiecePrice,'Corrected price changed; review required');
    return null;
  }
  assert.equal(Number(p.price),expectedRate,'Base rate changed; review required');
  assert(/سعر المتر|السعر للمتر/.test(p.description),'Explicit per-metre description required');
  assert.equal(groups.length,1,'Review multiple variant groups');
  assert.equal(groups[0].group_code,'size');assert.equal(options.length,1);assert.equal(variants.length,1);
  const option=options[0],variant=variants[0];
  const size=parseDimensions(option.label_ar||option.option_code);
  assert(size,'Missing dimensions');assert.deepEqual(parseDimensions(p.description),size,'Conflicting dimensions');
  assert.equal(Number(option.price_delta),0,'Existing price delta requires review');
  for(const old of [option.price_override,variant.price_override])
    assert(old==null||Number(old)===expectedRate,'Existing full-piece override requires review');
  assert(variant.discounted_price_override==null,'Review variant-specific discount');
  assert.equal(variant.selections_json.length,1);assert.equal(variant.selections_json[0].optionCode,option.option_code);
  const price=Math.round(expectedRate*size.area*100)/100;
  const discountedPrice=p.discounted_price==null?null:Math.round(Number(p.discounted_price)*size.area*100)/100;
  assert(discountedPrice==null||(discountedPrice>=0&&discountedPrice<price),'Invalid discount');
  const labelAr=`عرض ${size.width} م × طول ${size.length} م`;
  const labelEn=`Width ${size.width} m × length ${size.length} m`;
  const facts=`العرض: ${size.width} متر. الطول: ${size.length} متر. المساحة: ${size.area} م².`;
  const prefix=p.description.split(/سعر المتر|السعر للمتر/)[0].trim().replace(/[.،\s]+$/,'');
  const description=`${prefix}.\n${facts}\nسعر المتر المربع: ${expectedRate.toLocaleString('en-US')} دينار. سعر القطعة كاملة بهذا المقاس: ${price.toLocaleString('en-US')} دينار. الكمية 1 تعني قطعة واحدة كاملة بهذا المقاس.`;
  const correction={id:MARKER,basis:'full_piece',pricePerSquareMeter:expectedRate,widthMeters:size.width,lengthMeters:size.length,areaSquareMeters:size.area,fullPiecePrice:price};
  const attribute={code:'dimensions',labelAr:'الأبعاد والمساحة',labelEn:'Dimensions and area',valueText:`${labelAr}؛ المساحة ${size.area} م²`,valueUnit:null,showInCard:true,showInDetails:true,sortOrder:0,metadata:{areaPriceCorrection:MARKER}};
  const metadata=structuredClone(p.metadata_json||{});
  assert(metadata.richCatalog,'Missing compatibility snapshot');
  metadata.areaPriceCorrection=correction;
  metadata.richCatalog.attributes=[...(metadata.richCatalog.attributes||[]),attribute];
  assert.equal(metadata.richCatalog.variantGroups.length,1);
  assert.equal(metadata.richCatalog.variantGroups[0].options.length,1);
  Object.assign(metadata.richCatalog.variantGroups[0].options[0],{labelAr,labelEn,priceOverride:price,priceDelta:0});
  assert.equal(metadata.richCatalog.variants.length,1);
  Object.assign(metadata.richCatalog.variants[0],{priceOverride:price,discountedPriceOverride:discountedPrice});
  return {productId:Number(p.id),name:p.name,expectedRate,price,discountedPrice,description,labelAr,labelEn,attribute,metadata,size,optionId:Number(option.id),variantId:Number(variant.id)};
}
async function main(){
 const {Client}=require('pg');const fs=require('fs');const path=require('path');const {pathToFileURL}=require('url');
 const apply=process.argv.includes('--apply')||process.env.MORA_APPLY==='yes';
 if(apply&&!process.argv.includes('--allow-production')&&process.env.MORA_PRODUCTION_AUTH!=='yes')throw Error('Explicit production opt-in required');
 const c=new Client({connectionString:process.env.DATABASE_URL,statement_timeout:12000,connectionTimeoutMillis:10000,application_name:'authorized-mora-area-price-correction'});
 await c.connect();let committed=false;
 try{
 await c.query(apply?'BEGIN':'BEGIN READ ONLY');await c.query("SET LOCAL lock_timeout='3s'");
 const merchant=(await c.query('SELECT id,name FROM merchant WHERE id=16')).rows[0];assert.equal(merchant?.name,'مورا الاسبانية');
 const ids=[...EXPECTED_RATES.keys()];const lock=apply?' FOR UPDATE':'';
 const products=(await c.query('SELECT * FROM product WHERE merchant_id=16 AND id=ANY($1::bigint[]) ORDER BY id'+lock,[ids])).rows;assert.equal(products.length,ids.length);
 const groups=(await c.query('SELECT * FROM product_variant_group WHERE product_id=ANY($1::bigint[]) ORDER BY id'+lock,[ids])).rows;
 const options=(await c.query('SELECT * FROM product_variant_option WHERE group_id=ANY($1::bigint[]) ORDER BY id'+lock,[groups.map(g=>g.id)])).rows;
 const variants=(await c.query('SELECT * FROM product_variant WHERE product_id=ANY($1::bigint[]) ORDER BY id'+lock,[ids])).rows;
 const attributes=(await c.query('SELECT * FROM product_attribute WHERE product_id=ANY($1::bigint[])',[ids])).rows;
 const plans=[];
 for(const p of products){const gs=groups.filter(g=>g.product_id===p.id),os=options.filter(o=>gs.some(g=>g.id===o.group_id)),vs=variants.filter(v=>v.product_id===p.id);const plan=buildPlan(p,gs,os,vs,EXPECTED_RATES.get(Number(p.id)));if(plan){assert(!attributes.some(a=>a.product_id===p.id&&a.attribute_code==='dimensions'),'Existing dimension attribute needs review');plans.push(plan);}}
 console.log(JSON.stringify({mode:apply?'APPLY':'DRY_RUN',count:plans.length,changes:plans.map(p=>({productId:p.productId,name:p.name,from:p.expectedRate,to:p.price,label:p.labelAr}))}));
 if(!apply||!plans.length){await c.query('ROLLBACK');return;}
 for(const p of plans){
 const before={product:products.find(r=>Number(r.id)===p.productId),variant:variants.find(r=>Number(r.id)===p.variantId),option:options.find(r=>Number(r.id)===p.optionId)};
 const r=await c.query('UPDATE product SET price=$1,discounted_price=$2,description=$3,metadata_json=$4,updated_at=NOW() WHERE id=$5 AND merchant_id=16 AND price=$6',[p.price,p.discountedPrice,p.description,p.metadata,p.productId,p.expectedRate]);assert.equal(r.rowCount,1);
 const v=await c.query('UPDATE product_variant SET price_override=$1,discounted_price_override=$2,updated_at=NOW() WHERE id=$3 AND product_id=$4',[p.price,p.discountedPrice,p.variantId,p.productId]);assert.equal(v.rowCount,1);
 const o=await c.query('UPDATE product_variant_option SET label_ar=$1,label_en=$2,price_override=$3,price_delta=0,updated_at=NOW() WHERE id=$4',[p.labelAr,p.labelEn,p.price,p.optionId]);assert.equal(o.rowCount,1);
 await c.query(`INSERT INTO product_attribute(product_id,attribute_code,label_ar,label_en,value_text,show_in_card,show_in_details,sort_order,metadata_json) VALUES($1,'dimensions',$2,$3,$4,true,true,0,$5)`,[p.productId,p.attribute.labelAr,p.attribute.labelEn,p.attribute.valueText,p.attribute.metadata]);
 await c.query(`INSERT INTO admin_audit_event(actor_role,action_key,summary,target_type,target_id,target_label,metadata,before_json,after_json,reason) VALUES('authorized_operator','product.area_price_correction','Correct full carpet piece price and dimensions','product',$1,$2,$3,$4,$5,$6)`,[p.productId,p.name,p.metadata.areaPriceCorrection,before,p,'Owner requested area × per-square-metre price; preserve identifiers, stock, availability, coupons and existing orders.']);
 }
 // Validate every persisted product/option/variant while still in the transaction.
 const check=(await c.query(`SELECT p.id,p.price,v.price_override variant_price,o.price_override option_price,p.is_available,v.stock_quantity,p.metadata_json FROM product p JOIN product_variant v ON v.product_id=p.id JOIN product_variant_group g ON g.product_id=p.id JOIN product_variant_option o ON o.group_id=g.id WHERE p.id=ANY($1::bigint[]) ORDER BY p.id`,[plans.map(p=>p.productId)])).rows;
 assert.equal(check.length,plans.length);
 for(const row of check){const plan=plans.find(p=>p.productId===Number(row.id));assert.equal(Number(row.price),plan.price);assert.equal(Number(row.variant_price),plan.price);assert.equal(Number(row.option_price),plan.price);assert.equal(row.is_available,products.find(p=>p.id===row.id).is_available);assert.equal(row.stock_quantity,variants.find(v=>v.product_id===row.id).stock_quantity);assert.equal(row.metadata_json.areaPriceCorrection.id,MARKER);}
 await c.query('COMMIT');committed=true;console.log('COMMITTED',plans.length);
 const root=fs.existsSync('/app/src/modules/merchants/merchants.repo.js')?'/app':fs.existsSync('/app/backend/src/modules/merchants/merchants.repo.js')?'/app/backend':path.resolve(__dirname,'../..');
 const mod=await import(pathToFileURL(path.join(root,'src/modules/merchants/merchants.repo.js')).href);
 const redisMod=await import(pathToFileURL(path.join(root,'src/config/redis.js')).href);
 try{const redis=await redisMod.getRedisClient();assert(redis,'Catalog committed but cache invalidation unavailable');const previous=await redis.get('merchant:catalog:ver:16');await mod.invalidateMerchantCatalogCache(16);const next=await redis.get('merchant:catalog:ver:16');assert(Number(next)>Number(previous||0));console.log('CACHE_INVALIDATED',next);}finally{await redisMod.closeRedisClient();const db=await import(pathToFileURL(path.join(root,'src/config/db.js')).href);await Promise.all([db.pool.end(),db.migrationPool.end()]);}
 }catch(e){if(!committed)await c.query('ROLLBACK').catch(()=>{});if(committed)console.error('Catalog already committed; do not multiply prices again.');throw e;}finally{await c.end();}
}
module.exports={parseDimensions,buildPlan,EXPECTED_RATES,MARKER};
if(require.main===module||process.env.MORA_REMOTE_RUN==='yes')main().catch(e=>{console.error(e.message);process.exitCode=1;});

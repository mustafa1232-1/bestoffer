export const OPEN_MARKET_CATALOG = {
  electronics: {
    subcategories: {
      phones: { brands: ["apple", "samsung", "xiaomi", "redmi", "poco", "huawei", "honor", "oppo", "realme", "oneplus", "google", "nokia", "motorola", "infinix", "tecno", "itel", "vivo", "nothing", "zte", "asus", "lenovo", "sony", "meizu", "alcatel", "blackberry", "htc", "other"], fields: ["storage", "ram", "batteryHealth", "color", "sim", "warranty"] },
      tablets: { brands: ["apple", "samsung", "xiaomi", "huawei", "honor", "lenovo", "microsoft", "amazon"], fields: ["storage", "ram", "screenSize", "connectivity", "color", "warranty"] },
      laptops: { brands: ["apple", "dell", "hp", "lenovo", "asus", "acer", "msi", "microsoft", "razer", "huawei"], fields: ["processor", "ram", "storage", "gpu", "screenSize", "warranty"] },
      televisions: { brands: ["samsung", "lg", "sony", "tcl", "hisense", "skyworth", "panasonic", "sharp", "toshiba", "xiaomi"], fields: ["screenSize", "resolution", "smartTv", "warranty"] },
      gaming: { brands: ["sony", "microsoft", "nintendo", "steam", "asus", "lenovo", "logitech", "razer"], fields: ["model", "storage", "includedAccessories", "warranty"] },
      cameras: { brands: ["canon", "nikon", "sony", "fujifilm", "panasonic", "gopro", "dji"], fields: ["model", "resolution", "lens", "includedAccessories", "warranty"] },
      audio: { brands: ["apple", "samsung", "sony", "jbl", "bose", "anker", "huawei", "xiaomi", "marshall", "beats"], fields: ["deviceType", "connectivity", "color", "warranty"] },
      accessories: { brands: ["apple", "samsung", "anker", "belkin", "baseus", "ugreen", "logitech", "razer", "xiaomi", "other"], fields: ["deviceType", "compatibleWith", "color", "warranty"] },
    },
  },
  appliances: {
    subcategories: {
      cookers: { brands: ["lg", "samsung", "beko", "bosch", "ariston", "gorenje", "haas", "supergeneral", "nikai", "toshiba", "sharp", "other"], fields: ["burnerCount", "fuelType", "ovenType", "width", "color", "warranty"] },
      refrigerators: { brands: ["lg", "samsung", "bosch", "beko", "toshiba", "sharp", "hitachi", "haier", "hisense", "supergeneral", "nikai"], fields: ["capacity", "doorCount", "inverter", "color", "warranty"] },
      washers: { brands: ["lg", "samsung", "bosch", "beko", "toshiba", "sharp", "haier", "hisense", "supergeneral"], fields: ["capacityKg", "washerType", "inverter", "color", "warranty"] },
      air_conditioners: { brands: ["lg", "samsung", "gree", "midea", "carrier", "haier", "hisense", "aux", "toshiba", "supergeneral"], fields: ["capacityTon", "acType", "inverter", "warranty"] },
      ovens: { brands: ["bosch", "beko", "ariston", "gorenje", "samsung", "lg", "panasonic", "nikai"], fields: ["capacity", "ovenType", "power", "color", "warranty"] },
      small_appliances: { brands: ["philips", "tefal", "kenwood", "braun", "moulinex", "delonghi", "blackdecker", "nikai", "xiaomi", "other"], fields: ["deviceType", "power", "color", "warranty"] },
    },
  },
  clothes: {
    subcategories: {
      men: { brands: ["zara", "hm", "lcwaikiki", "defacto", "nike", "adidas", "puma", "levis", "tommy", "local", "other"], fields: ["clothingType", "size", "color", "material", "season"] },
      women: { brands: ["zara", "hm", "mango", "lcwaikiki", "defacto", "nike", "adidas", "shein", "local", "other"], fields: ["clothingType", "size", "color", "material", "season"] },
      children: { brands: ["zara", "hm", "lcwaikiki", "defacto", "mothercare", "carters", "local", "other"], fields: ["clothingType", "ageGroup", "size", "color", "material"] },
      shoes: { brands: ["nike", "adidas", "puma", "newbalance", "skechers", "vans", "converse", "local", "other"], fields: ["shoeSize", "color", "material", "gender"] },
      bags: { brands: ["zara", "mango", "adidas", "nike", "samsonite", "local", "other"], fields: ["bagType", "color", "material"] },
    },
  },
  furniture: {
    subcategories: {
      sofas: { brands: ["local", "ikea", "homecentre", "other"], fields: ["seatCount", "material", "color", "dimensions"] },
      bedrooms: { brands: ["local", "ikea", "homecentre", "other"], fields: ["setPieces", "bedSize", "material", "color"] },
      tables: { brands: ["local", "ikea", "homecentre", "other"], fields: ["tableType", "material", "color", "dimensions"] },
      office: { brands: ["local", "ikea", "homecentre", "other"], fields: ["furnitureType", "material", "color", "dimensions"] },
      storage: { brands: ["local", "ikea", "homecentre", "other"], fields: ["furnitureType", "material", "color", "dimensions"] },
    },
  },
  kids: { subcategories: {
    strollers: { brands: ["chicco", "graco", "joie", "mothercare", "babyzen", "other"], fields: ["ageGroup", "color", "maxWeight"] },
    toys: { brands: ["lego", "fisherprice", "hasbro", "mattel", "other"], fields: ["ageGroup", "toyType", "material"] },
    baby_gear: { brands: ["chicco", "graco", "joie", "mothercare", "other"], fields: ["deviceType", "ageGroup", "color"] },
  } },
  sports: { subcategories: {
    fitness: { brands: ["nike", "adidas", "reebok", "decathlon", "other"], fields: ["deviceType", "maxWeight", "dimensions"] },
    football: { brands: ["nike", "adidas", "puma", "molten", "other"], fields: ["deviceType", "size", "color"] },
    bicycles: { brands: ["giant", "trek", "specialized", "scott", "other"], fields: ["wheelSize", "frameSize", "gearCount", "color"] },
  } },
  tools: { subcategories: {
    power_tools: { brands: ["bosch", "makita", "dewalt", "stanley", "total", "ingco", "other"], fields: ["toolType", "power", "voltage", "warranty"] },
    hand_tools: { brands: ["stanley", "total", "ingco", "bosch", "other"], fields: ["toolType", "material"] },
  } },
  vehicles: { subcategories: {
    cars: { brands: ["toyota", "hyundai", "kia", "nissan", "chevrolet", "ford", "gmc", "dodge", "jeep", "lexus", "bmw", "mercedes", "chery", "mg", "geely", "other"], fields: ["model", "modelYear", "mileage", "vehicleFuel", "transmission", "engineSize", "color"] },
    motorcycles: { brands: ["honda", "yamaha", "suzuki", "kawasaki", "bmw", "other"], fields: ["model", "modelYear", "mileage", "engineSize", "color"] },
    spare_parts: { brands: ["toyota", "hyundai", "kia", "nissan", "chevrolet", "ford", "gmc", "bmw", "mercedes", "other"], fields: ["partType", "compatibleWith", "modelYear"] },
  } },
  books: { subcategories: {
    school: { brands: ["other"], fields: ["bookType", "educationLevel", "language"] },
    university: { brands: ["other"], fields: ["bookType", "specialization", "language"] },
    novels: { brands: ["other"], fields: ["author", "language", "coverType"] },
    references: { brands: ["other"], fields: ["author", "specialization", "language"] },
  } },
  beauty: { subcategories: {
    perfume: { brands: ["dior", "chanel", "gucci", "versace", "armani", "lattafa", "rasasi", "other"], fields: ["productType", "volume", "gender", "authenticity"] },
    skincare: { brands: ["cerave", "larocheposay", "theordinary", "nivea", "garnier", "other"], fields: ["productType", "skinType", "volume", "expiryDate"] },
    makeup: { brands: ["maybelline", "loreal", "mac", "nyx", "other"], fields: ["productType", "color", "expiryDate"] },
  } },
  food: { subcategories: {
    homemade: { brands: ["local"], fields: ["foodType", "weight", "productionDate", "expiryDate"] },
    sweets: { brands: ["local", "other"], fields: ["foodType", "weight", "productionDate", "expiryDate"] },
    farm_products: { brands: ["local", "other"], fields: ["foodType", "weight", "productionDate", "expiryDate"] },
  } },
  collectibles: { subcategories: {
    antiques: { brands: ["other"], fields: ["itemAge", "material", "dimensions"] },
    coins: { brands: ["other"], fields: ["country", "itemAge", "material"] },
    art: { brands: ["local", "other"], fields: ["artist", "material", "dimensions"] },
  } },
};

export function getCatalogNode(category, subcategory) {
  return OPEN_MARKET_CATALOG[category]?.subcategories?.[subcategory] || null;
}

export const OPEN_MARKET_CATEGORY_CODES = new Set([
  ...Object.keys(OPEN_MARKET_CATALOG), "other",
]);

const SEARCH_ALIASES = new Map(Object.entries({
  "هاتف":"phones", "هواتف":"phones", "موبايل":"phones", "موبايلات":"phones", "تلفون":"phones",
  "ايفون":"apple", "آيفون":"apple", "سامسونج":"samsung", "شاومي":"xiaomi", "هواوي":"huawei", "هونر":"honor", "اوبو":"oppo", "ريلمي":"realme",
  "رام":"ram", "رامات":"ram", "ذاكره":"storage", "ذاكرة":"storage", "خزن":"storage", "تخزين":"storage",
  "بطاريه":"batteryHealth", "بطارية":"batteryHealth", "شحن":"batteryHealth",
  "حاسبه":"laptops", "حاسبة":"laptops", "لابتوب":"laptops", "لابتوبات":"laptops", "تابلت":"tablets",
  "تلفزيون":"televisions", "شاشه":"televisions", "شاشة":"televisions",
  "طباخ":"cookers", "طباخات":"cookers", "عيون":"burnerCount", "عين":"burnerCount",
  "ثلاجه":"refrigerators", "ثلاجة":"refrigerators", "غساله":"washers", "غسالة":"washers", "سبلت":"air_conditioners", "مكيف":"air_conditioners",
  "ملابس":"clothes", "رجالي":"men", "نسائي":"women", "اطفال":"children", "أطفال":"children", "قياس":"size", "مقاس":"size", "لون":"color",
  "سياره":"cars", "سيارة":"cars", "سيارات":"cars", "موديل":"modelYear", "ممشى":"mileage", "كيلومترات":"mileage",
  "كنبه":"sofas", "كنبة":"sofas", "كنبات":"sofas", "صوفه":"sofas", "اثاث":"furniture", "أثاث":"furniture",
}));

export function buildOpenMarketSearchQuery(value) {
  const normalized = String(value || "")
    .trim().toLowerCase().replace(/[أإآ]/g, "ا").replace(/ة/g, "ه")
    .replace(/[^\p{L}\p{N}]+/gu, " ").trim().slice(0, 120);
  if (!normalized) return null;
  const tokens = normalized.split(/\s+/).slice(0, 12).map((token) => SEARCH_ALIASES.get(token) || token);
  return [...new Set(tokens)].join(" ");
}

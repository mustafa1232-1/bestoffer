import { upsertSectionAvailability } from '../modules/sections/sections.repo.js';

const sectionKey = String(process.argv[2] || '').trim().toLowerCase();
const status = String(process.argv[3] || '').trim().toLowerCase();
const allowedSections = new Set([
  'shopping',
  'taxi',
  'services',
  'pharmacy',
  'community',
  'jobs',
  'real_estate',
  'cars',
]);
const allowedStatuses = new Set([
  'open',
  'coming_soon',
  'maintenance',
  'temporarily_closed',
]);

if (!allowedSections.has(sectionKey) || !allowedStatuses.has(status)) {
  console.error(
    'Usage: node src/scripts/setSectionAvailability.js <section> <status>',
  );
  process.exit(2);
}

const displayNames = {
  shopping: 'التسوق',
  taxi: 'التكسي',
  services: 'الخدمات',
  pharmacy: 'الصيدلية',
  community: 'المجتمع',
  jobs: 'الوظائف',
  real_estate: 'العقارات',
  cars: 'السيارات',
};

const sortOrders = {
  shopping: 10,
  taxi: 20,
  services: 30,
  pharmacy: 40,
  community: 50,
  jobs: 60,
  real_estate: 70,
  cars: 80,
};

const result = await upsertSectionAvailability({
  sectionKey,
  displayName: displayNames[sectionKey],
  surfaceScope: 'user',
  status,
  isVisible: true,
  userMessage: null,
  sortOrder: sortOrders[sectionKey],
  allowExistingActiveAccess: true,
  metadata:
    sectionKey === 'shopping' || sectionKey === 'taxi'
      ? {
          schedule: {
            openTime: '08:00',
            timeZone: 'Asia/Baghdad',
            closeTime: '00:00',
          },
        }
      : {},
  actorUserId: null,
});

console.log(JSON.stringify(result, null, 2));
process.exit(0);

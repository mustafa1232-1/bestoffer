# Static API route inventory

Generated from current worktree on 2026-10-21. Paths below are router-local declarations; combine with the applicable mount. This is not an authorization matrix. Authentication, role, ownership, feature flags, and handler logic must still be checked.

Found **1039** static HTTP declarations across **37** route files.

## Mounts in app.js

`prefix` is mounted for `/api` and `/api/v1` in app.js. Nested router mounts inside modules and ops-specific routers may add prefixes; source locations are preserved below.

| Mount expression | Router | Source |
| --- | --- | --- |

| `${prefix}/auth` | `authRouter` | `backend/src/app.js:404` |

| `${prefix}/users` | `usersRouter` | `backend/src/app.js:405` |

| `${prefix}/account` | `accountRouter` | `backend/src/app.js:406` |

| `${prefix}/admin` | `adminRouter` | `backend/src/app.js:407` |

| `${prefix}/merchants` | `merchantsRouter` | `backend/src/app.js:408` |

| `${prefix}/owner` | `ownerRouter` | `backend/src/app.js:409` |

| `${prefix}/orders` | `ordersRouter` | `backend/src/app.js:410` |

| `${prefix}/delivery` | `deliveryRouter` | `backend/src/app.js:411` |

| `${prefix}/notifications` | `notificationsRouter` | `backend/src/app.js:412` |

| `${prefix}/paid-upgrades` | `paidUpgradesRouter` | `backend/src/app.js:413` |

| `${prefix}/coupons` | `couponsRouter` | `backend/src/app.js:414` |

| `${prefix}/assistant` | `assistantRouter` | `backend/src/app.js:415` |

| `${prefix}/mimo` | `mimoRouter` | `backend/src/app.js:416` |

| `${prefix}/payments` | `paymentsRouter` | `backend/src/app.js:417` |

| `${prefix}/cars` | `carsRouter` | `backend/src/app.js:418` |

| `${prefix}/behavior` | `behaviorRouter` | `backend/src/app.js:419` |

| `${prefix}/taxi` | `taxiRouter` | `backend/src/app.js:420` |

| `${prefix}/real-estate` | `realEstateRouter` | `backend/src/app.js:421` |

| `${prefix}/sections` | `sectionAvailabilityPublicRouter` | `backend/src/app.js:422` |

| `${prefix}/settings` | `settingsPublicRouter` | `backend/src/app.js:423` |

| `${prefix}/support` | `supportRouter` | `backend/src/app.js:424` |

| `${prefix}/staff` | `staffRouter` | `backend/src/app.js:425` |

| `${prefix}/guides` | `guidesRouter` | `backend/src/app.js:426` |

| `${prefix}/games` | `gamesRouter` | `backend/src/app.js:427` |

| `${prefix}/services/public` | `servicesPublicRouter` | `backend/src/app.js:428` |

| `${prefix}/services/provider` | `servicesProviderRouter` | `backend/src/app.js:429` |

| `${prefix}/services/requests` | `servicesRequestsRouter` | `backend/src/app.js:430` |

| `${prefix}/services/reviews` | `servicesReviewsRouter` | `backend/src/app.js:431` |

| `${prefix}/pharmacy` | `pharmacyRouter` | `backend/src/app.js:432` |

| `${prefix}/products` | `productsRouter` | `backend/src/app.js:433` |

| `${prefix}/realtime` | `realtimeRouter` | `backend/src/app.js:434` |

| `${prefix}/security` | `securityRouter` | `backend/src/app.js:435` |

| `${prefix}/feed` | `feedRouter` | `backend/src/app.js:436` |

| `${prefix}/jobs` | `jobsRouter` | `backend/src/app.js:437` |

| `${prefix}/company` | `companyRouter` | `backend/src/app.js:438` |

| `${prefix}/hr` | `hrRouter` | `backend/src/app.js:439` |

| `${prefix}/accountant` | `accountantRouter` | `backend/src/app.js:440` |

| `${prefix}/commerce` | `commerceRouter` | `backend/src/app.js:451` |

| `${prefix}/admin/paid-upgrades` | `paidUpgradesAdminRouter` | `backend/src/app.js:453` |

| `${prefix}/admin/merchant-subscriptions` | `subscriptionsAdminRouter` | `backend/src/app.js:454` |

| `${prefix}/admin/real-estate` | `realEstateAdminRouter` | `backend/src/app.js:455` |

| `${prefix}/admin/services` | `servicesAdminRouter` | `backend/src/app.js:456` |

| `${prefix}/admin/sections` | `sectionAvailabilityAdminRouter` | `backend/src/app.js:457` |


## Router declarations

| Router | Method | Local path | Source |
| --- | --- | --- | --- |

| `accountantRouter` | GET | `/summary` | `backend/src/modules/accountant/accountant.routes.js:13` |

| `accountantRouter` | GET | `/pending-delivery-settlements` | `backend/src/modules/accountant/accountant.routes.js:14` |

| `accountantRouter` | POST | `/pending-delivery-settlements/:settlementId/confirm` | `backend/src/modules/accountant/accountant.routes.js:15` |

| `accountantRouter` | POST | `/opening-balance` | `backend/src/modules/accountant/accountant.routes.js:20` |

| `accountantRouter` | POST | `/expenses` | `backend/src/modules/accountant/accountant.routes.js:25` |

| `accountantRouter` | GET | `/ledger` | `backend/src/modules/accountant/accountant.routes.js:26` |

| `accountantRouter` | GET | `/payroll/pending-batches` | `backend/src/modules/accountant/accountant.routes.js:27` |

| `accountantRouter` | GET | `/payroll/batches/:batchId` | `backend/src/modules/accountant/accountant.routes.js:28` |

| `accountantRouter` | POST | `/payroll/batches/:batchId/acknowledge` | `backend/src/modules/accountant/accountant.routes.js:29` |

| `accountantRouter` | POST | `/payroll/items/:itemId/pay` | `backend/src/modules/accountant/accountant.routes.js:34` |

| `adminRouter` | GET | `/analytics` | `backend/src/modules/admin/admin.routes.js:29` |

| `adminRouter` | GET | `/approval-inbox` | `backend/src/modules/admin/admin.routes.js:30` |

| `adminRouter` | GET | `/audit-feed` | `backend/src/modules/admin/admin.routes.js:31` |

| `adminRouter` | GET | `/ai/chat-users` | `backend/src/modules/admin/admin.routes.js:32` |

| `adminRouter` | GET | `/ai/chat-users/:customerUserId/sessions` | `backend/src/modules/admin/admin.routes.js:37` |

| `adminRouter` | GET | `/ai/chat-sessions` | `backend/src/modules/admin/admin.routes.js:42` |

| `adminRouter` | GET | `/ai/chat-sessions/:sessionId/messages` | `backend/src/modules/admin/admin.routes.js:47` |

| `adminRouter` | GET | `/customers/insights` | `backend/src/modules/admin/admin.routes.js:52` |

| `adminRouter` | GET | `/ad-board/items` | `backend/src/modules/admin/admin.routes.js:53` |

| `adminRouter` | GET | `/ad-board/merchants/:merchantId/products` | `backend/src/modules/admin/admin.routes.js:54` |

| `adminRouter` | GET | `/customers/:customerUserId/insights` | `backend/src/modules/admin/admin.routes.js:59` |

| `adminRouter` | GET | `/orders/print-report` | `backend/src/modules/admin/admin.routes.js:64` |

| `adminRouter` | GET | `/orders/overview` | `backend/src/modules/admin/admin.routes.js:65` |

| `adminRouter` | GET | `/orders/overview/:merchantId` | `backend/src/modules/admin/admin.routes.js:66` |

| `adminRouter` | GET | `/merchants` | `backend/src/modules/admin/admin.routes.js:67` |

| `adminRouter` | GET | `/store-activities` | `backend/src/modules/admin/admin.routes.js:68` |

| `adminRouter` | GET | `/store-activities/:activityType/catalog-templates` | `backend/src/modules/admin/admin.routes.js:69` |

| `adminRouter` | GET | `/merchants/pending` | `backend/src/modules/admin/admin.routes.js:74` |

| `adminRouter` | GET | `/delivery/pending` | `backend/src/modules/admin/admin.routes.js:75` |

| `adminRouter` | GET | `/taxi-captains/pending` | `backend/src/modules/admin/admin.routes.js:76` |

| `adminRouter` | GET | `/settlements/pending` | `backend/src/modules/admin/admin.routes.js:77` |

| `adminRouter` | GET | `/owners/available` | `backend/src/modules/admin/admin.routes.js:78` |

| `adminRouter` | GET | `/taxi-captains/subscription/pending-payments` | `backend/src/modules/admin/admin.routes.js:79` |

| `adminRouter` | GET | `/taxi-captains/profile-edit-requests/pending` | `backend/src/modules/admin/admin.routes.js:84` |

| `adminRouter` | GET | `/social-reports/posts` | `backend/src/modules/admin/admin.routes.js:89` |

| `adminRouter` | GET | `/social-reports/stories` | `backend/src/modules/admin/admin.routes.js:90` |

| `adminRouter` | GET | `/social-reports/users` | `backend/src/modules/admin/admin.routes.js:91` |

| `adminRouter` | GET | `/taxi/coupons` | `backend/src/modules/admin/admin.routes.js:92` |

| `adminRouter` | GET | `/taxi/coupons/targets/lookups` | `backend/src/modules/admin/admin.routes.js:93` |

| `adminRouter` | GET | `/taxi/captains/:captainUserId/details` | `backend/src/modules/admin/admin.routes.js:98` |

| `adminRouter` | GET | `/taxi/contests` | `backend/src/modules/admin/admin.routes.js:103` |

| `adminRouter` | GET | `/taxi/complaints` | `backend/src/modules/admin/admin.routes.js:104` |

| `adminRouter` | GET | `/taxi/rides/emergencies` | `backend/src/modules/admin/admin.routes.js:106` |

| `adminRouter` | POST | `/taxi/rides/:rideId/emergency-cancel` | `backend/src/modules/admin/admin.routes.js:111` |

| `adminRouter` | GET | `/monitoring/overview` | `backend/src/modules/admin/admin.routes.js:118` |

| `adminRouter` | GET | `/monitoring/taxi/rides` | `backend/src/modules/admin/admin.routes.js:123` |

| `adminRouter` | GET | `/monitoring/taxi/rides/:rideId` | `backend/src/modules/admin/admin.routes.js:128` |

| `adminRouter` | GET | `/monitoring/orders` | `backend/src/modules/admin/admin.routes.js:133` |

| `adminRouter` | GET | `/monitoring/orders/:orderId` | `backend/src/modules/admin/admin.routes.js:138` |

| `adminRouter` | POST | `/monitoring/orders/:orderId/assign-courier` | `backend/src/modules/admin/admin.routes.js:143` |

| `adminRouter` | GET | `/monitoring/delivery/couriers` | `backend/src/modules/admin/admin.routes.js:148` |

| `adminRouter` | GET | `/monitoring/delivery/couriers/:courierId` | `backend/src/modules/admin/admin.routes.js:153` |

| `adminRouter` | GET | `/monitoring/services/requests` | `backend/src/modules/admin/admin.routes.js:158` |

| `adminRouter` | GET | `/monitoring/services/requests/:requestId` | `backend/src/modules/admin/admin.routes.js:163` |

| `adminRouter` | GET | `/monitoring/real-estate/listings` | `backend/src/modules/admin/admin.routes.js:168` |

| `adminRouter` | GET | `/monitoring/real-estate/listings/:listingId` | `backend/src/modules/admin/admin.routes.js:173` |

| `adminRouter` | GET | `/monitoring/cars/listings` | `backend/src/modules/admin/admin.routes.js:178` |

| `adminRouter` | GET | `/monitoring/cars/listings/:listingId` | `backend/src/modules/admin/admin.routes.js:183` |

| `adminRouter` | GET | `/monitoring/jobs` | `backend/src/modules/admin/admin.routes.js:188` |

| `adminRouter` | GET | `/monitoring/jobs/:jobId` | `backend/src/modules/admin/admin.routes.js:193` |

| `adminRouter` | GET | `/monitoring/jobs/:jobId/applications` | `backend/src/modules/admin/admin.routes.js:198` |

| `adminRouter` | GET | `/monitoring/jobs/applications/:applicationId` | `backend/src/modules/admin/admin.routes.js:203` |

| `adminRouter` | GET | `/monitoring/jobs/applications/:applicationId/cv` | `backend/src/modules/admin/admin.routes.js:208` |

| `adminRouter` | GET | `/monitoring/community/users` | `backend/src/modules/admin/admin.routes.js:213` |

| `adminRouter` | GET | `/monitoring/community/users/:userId` | `backend/src/modules/admin/admin.routes.js:218` |

| `adminRouter` | GET | `/monitoring/community/users/:userId/content` | `backend/src/modules/admin/admin.routes.js:223` |

| `adminRouter` | GET | `/monitoring/community/users/:userId/reports` | `backend/src/modules/admin/admin.routes.js:228` |

| `adminRouter` | GET | `/settings/support` | `backend/src/modules/admin/admin.routes.js:235` |

| `adminRouter` | PUT | `/settings/support` | `backend/src/modules/admin/admin.routes.js:240` |

| `adminRouter` | POST | `/support/tickets` | `backend/src/modules/admin/admin.routes.js:248` |

| `adminRouter` | GET | `/support/tickets` | `backend/src/modules/admin/admin.routes.js:253` |

| `adminRouter` | GET | `/support/presence/me` | `backend/src/modules/admin/admin.routes.js:258` |

| `adminRouter` | PUT | `/support/presence/me` | `backend/src/modules/admin/admin.routes.js:263` |

| `adminRouter` | GET | `/support/presence` | `backend/src/modules/admin/admin.routes.js:268` |

| `adminRouter` | GET | `/support/supervisor/overview` | `backend/src/modules/admin/admin.routes.js:273` |

| `adminRouter` | GET | `/support/reports/kpis` | `backend/src/modules/admin/admin.routes.js:278` |

| `adminRouter` | GET | `/support/canned-responses` | `backend/src/modules/admin/admin.routes.js:283` |

| `adminRouter` | POST | `/support/canned-responses` | `backend/src/modules/admin/admin.routes.js:288` |

| `adminRouter` | PUT | `/support/canned-responses/:responseId` | `backend/src/modules/admin/admin.routes.js:293` |

| `adminRouter` | GET | `/support/knowledge` | `backend/src/modules/admin/admin.routes.js:298` |

| `adminRouter` | POST | `/support/knowledge` | `backend/src/modules/admin/admin.routes.js:303` |

| `adminRouter` | PUT | `/support/knowledge/:articleId` | `backend/src/modules/admin/admin.routes.js:308` |

| `adminRouter` | GET | `/support/callbacks` | `backend/src/modules/admin/admin.routes.js:313` |

| `adminRouter` | PUT | `/support/callbacks/:callbackId` | `backend/src/modules/admin/admin.routes.js:318` |

| `adminRouter` | GET | `/support/tickets/:ticketId` | `backend/src/modules/admin/admin.routes.js:323` |

| `adminRouter` | GET | `/support/tickets/:ticketId/callbacks` | `backend/src/modules/admin/admin.routes.js:328` |

| `adminRouter` | POST | `/support/tickets/:ticketId/callbacks` | `backend/src/modules/admin/admin.routes.js:333` |

| `adminRouter` | GET | `/support/tickets/:ticketId/order-revisions` | `backend/src/modules/admin/admin.routes.js:338` |

| `adminRouter` | GET | `/support/tickets/:ticketId/order-context` | `backend/src/modules/admin/admin.routes.js:344` |

| `adminRouter` | POST | `/support/tickets/:ticketId/order-revisions` | `backend/src/modules/admin/admin.routes.js:350` |

| `adminRouter` | POST | `/support/tickets/:ticketId/assign` | `backend/src/modules/admin/admin.routes.js:357` |

| `adminRouter` | POST | `/support/tickets/:ticketId/join` | `backend/src/modules/admin/admin.routes.js:362` |

| `adminRouter` | POST | `/support/tickets/:ticketId/messages` | `backend/src/modules/admin/admin.routes.js:367` |

| `adminRouter` | GET | `/support/tickets/:ticketId/link-suggestions` | `backend/src/modules/admin/admin.routes.js:372` |

| `adminRouter` | POST | `/support/tickets/:ticketId/link` | `backend/src/modules/admin/admin.routes.js:377` |

| `adminRouter` | POST | `/support/tickets/:ticketId/transition` | `backend/src/modules/admin/admin.routes.js:382` |

| `adminRouter` | POST | `/support/tickets/:ticketId/resolve` | `backend/src/modules/admin/admin.routes.js:387` |

| `adminRouter` | POST | `/support/tickets/:ticketId/escalate` | `backend/src/modules/admin/admin.routes.js:392` |

| `adminRouter` | GET | `/orders/:orderId/revisions/:revisionId` | `backend/src/modules/admin/admin.routes.js:397` |

| `adminRouter` | PATCH | `/orders/:orderId/revisions/:revisionId` | `backend/src/modules/admin/admin.routes.js:402` |

| `adminRouter` | POST | `/orders/:orderId/revisions/:revisionId/submit` | `backend/src/modules/admin/admin.routes.js:409` |

| `adminRouter` | POST | `/orders/:orderId/revisions/:revisionId/apply` | `backend/src/modules/admin/admin.routes.js:416` |

| `adminRouter` | GET | `/employees/me/dashboard` | `backend/src/modules/admin/admin.routes.js:426` |

| `adminRouter` | GET | `/employees/lookup-users` | `backend/src/modules/admin/admin.routes.js:427` |

| `adminRouter` | GET | `/employees` | `backend/src/modules/admin/admin.routes.js:432` |

| `adminRouter` | GET | `/employees/:userId` | `backend/src/modules/admin/admin.routes.js:437` |

| `adminRouter` | POST | `/employees/create-account` | `backend/src/modules/admin/admin.routes.js:442` |

| `adminRouter` | POST | `/employees` | `backend/src/modules/admin/admin.routes.js:447` |

| `adminRouter` | PUT | `/employees/:userId` | `backend/src/modules/admin/admin.routes.js:452` |

| `adminRouter` | GET | `/employees/:userId/salary` | `backend/src/modules/admin/admin.routes.js:457` |

| `adminRouter` | PUT | `/employees/:userId/salary` | `backend/src/modules/admin/admin.routes.js:462` |

| `adminRouter` | GET | `/attendance` | `backend/src/modules/admin/admin.routes.js:469` |

| `adminRouter` | POST | `/attendance/:attendanceId/correct` | `backend/src/modules/admin/admin.routes.js:470` |

| `adminRouter` | GET | `/expenses` | `backend/src/modules/admin/admin.routes.js:475` |

| `adminRouter` | POST | `/expenses/:expenseId/review` | `backend/src/modules/admin/admin.routes.js:476` |

| `adminRouter` | GET | `/payroll/runs` | `backend/src/modules/admin/admin.routes.js:483` |

| `adminRouter` | POST | `/payroll/runs` | `backend/src/modules/admin/admin.routes.js:484` |

| `adminRouter` | GET | `/payroll/runs/:runId` | `backend/src/modules/admin/admin.routes.js:485` |

| `adminRouter` | POST | `/payroll/runs/:runId/calculate` | `backend/src/modules/admin/admin.routes.js:486` |

| `adminRouter` | POST | `/payroll/runs/:runId/submit` | `backend/src/modules/admin/admin.routes.js:491` |

| `adminRouter` | POST | `/payroll/runs/:runId/approve` | `backend/src/modules/admin/admin.routes.js:496` |

| `adminRouter` | POST | `/payroll/runs/:runId/release` | `backend/src/modules/admin/admin.routes.js:501` |

| `adminRouter` | POST | `/payroll/runs/:runId/mark-paid` | `backend/src/modules/admin/admin.routes.js:506` |

| `adminRouter` | POST | `/payroll/runs/:runId/acknowledge` | `backend/src/modules/admin/admin.routes.js:511` |

| `adminRouter` | POST | `/payroll/runs/:runId/archive` | `backend/src/modules/admin/admin.routes.js:516` |

| `adminRouter` | GET | `/evaluation/employees` | `backend/src/modules/admin/admin.routes.js:523` |

| `adminRouter` | GET | `/evaluation/employees/:userId` | `backend/src/modules/admin/admin.routes.js:528` |

| `adminRouter` | POST | `/evaluation/employees/:userId/review` | `backend/src/modules/admin/admin.routes.js:533` |

| `adminRouter` | GET | `/guides` | `backend/src/modules/admin/admin.routes.js:540` |

| `adminRouter` | POST | `/guides` | `backend/src/modules/admin/admin.routes.js:545` |

| `adminRouter` | GET | `/me/permissions` | `backend/src/modules/admin/admin.routes.js:552` |

| `adminRouter` | GET | `/rbac/catalog` | `backend/src/modules/admin/admin.routes.js:553` |

| `adminRouter` | GET | `/rbac/change-log` | `backend/src/modules/admin/admin.routes.js:558` |

| `adminRouter` | GET | `/rbac/roles` | `backend/src/modules/admin/admin.routes.js:563` |

| `adminRouter` | POST | `/rbac/roles` | `backend/src/modules/admin/admin.routes.js:568` |

| `adminRouter` | PUT | `/rbac/roles/:roleKey` | `backend/src/modules/admin/admin.routes.js:573` |

| `adminRouter` | POST | `/rbac/roles/:roleKey/copy` | `backend/src/modules/admin/admin.routes.js:578` |

| `adminRouter` | POST | `/rbac/roles/:roleKey/archive` | `backend/src/modules/admin/admin.routes.js:583` |

| `adminRouter` | GET | `/audit/events` | `backend/src/modules/admin/admin.routes.js:588` |

| `adminRouter` | GET | `/audit/employee-activity` | `backend/src/modules/admin/admin.routes.js:593` |

| `adminRouter` | GET | `/rbac/users/:userId/permissions` | `backend/src/modules/admin/admin.routes.js:598` |

| `adminRouter` | POST | `/rbac/users/:userId/permissions` | `backend/src/modules/admin/admin.routes.js:603` |

| `adminRouter` | DELETE | `/rbac/users/:userId/permissions/:permissionKey` | `backend/src/modules/admin/admin.routes.js:608` |

| `adminRouter` | POST | `/rbac/users/:userId/role` | `backend/src/modules/admin/admin.routes.js:613` |

| `adminRouter` | GET | `/taxi/kpi/overview` | `backend/src/modules/admin/admin.routes.js:618` |

| `adminRouter` | GET | `/taxi/reports` | `backend/src/modules/admin/admin.routes.js:619` |

| `adminRouter` | GET | `/ops/alerts` | `backend/src/modules/admin/admin.routes.js:620` |

| `adminRouter` | GET | `/ops/notifications/overview` | `backend/src/modules/admin/admin.routes.js:625` |

| `adminRouter` | GET | `/ops/device-push-health` | `backend/src/modules/admin/admin.routes.js:630` |

| `adminRouter` | GET | `/ops/crashes` | `backend/src/modules/admin/admin.routes.js:635` |

| `adminRouter` | GET | `/ops/feature-flags` | `backend/src/modules/admin/admin.routes.js:636` |

| `adminRouter` | GET | `/ops/permissions-matrix` | `backend/src/modules/admin/admin.routes.js:637` |

| `adminRouter` | GET | `/residence-change-requests` | `backend/src/modules/admin/admin.routes.js:642` |

| `adminRouter` | GET | `/profile-core-change-requests` | `backend/src/modules/admin/admin.routes.js:647` |

| `adminRouter` | GET | `/social-users` | `backend/src/modules/admin/admin.routes.js:652` |

| `adminRouter` | GET | `/social-restrictions/users/:userId` | `backend/src/modules/admin/admin.routes.js:653` |

| `adminRouter` | POST | `/users` | `backend/src/modules/admin/admin.routes.js:659` |

| `adminRouter` | GET | `/pin-reset-requests` | `backend/src/modules/admin/admin.routes.js:660` |

| `adminRouter` | POST | `/pin-reset-requests/:requestId/approve` | `backend/src/modules/admin/admin.routes.js:661` |

| `adminRouter` | POST | `/pin-reset-requests/:requestId/reject` | `backend/src/modules/admin/admin.routes.js:662` |

| `adminRouter` | POST | `/accounts/store` | `backend/src/modules/admin/admin.routes.js:664` |

| `adminRouter` | POST | `/accounts/taxi-captain` | `backend/src/modules/admin/admin.routes.js:672` |

| `adminRouter` | POST | `/ad-board/items` | `backend/src/modules/admin/admin.routes.js:682` |

| `adminRouter` | PATCH | `/merchants/:merchantId/approve` | `backend/src/modules/admin/admin.routes.js:688` |

| `adminRouter` | PATCH | `/ad-board/items/:itemId` | `backend/src/modules/admin/admin.routes.js:694` |

| `adminRouter` | PATCH | `/delivery/:deliveryUserId/approve` | `backend/src/modules/admin/admin.routes.js:700` |

| `adminRouter` | PATCH | `/delivery/:deliveryUserId/profile` | `backend/src/modules/admin/admin.routes.js:706` |

| `adminRouter` | PATCH | `/taxi-captains/:captainUserId/approve` | `backend/src/modules/admin/admin.routes.js:711` |

| `adminRouter` | PATCH | `/taxi-captains/:captainUserId/subscription/confirm-cash-payment` | `backend/src/modules/admin/admin.routes.js:717` |

| `adminRouter` | PATCH | `/taxi-captains/:captainUserId/subscription/discount` | `backend/src/modules/admin/admin.routes.js:722` |

| `adminRouter` | PATCH | `/taxi-captains/profile-edit-requests/:requestId/approve` | `backend/src/modules/admin/admin.routes.js:727` |

| `adminRouter` | PATCH | `/taxi-captains/profile-edit-requests/:requestId/reject` | `backend/src/modules/admin/admin.routes.js:732` |

| `adminRouter` | POST | `/social-reports/posts/:postId/review` | `backend/src/modules/admin/admin.routes.js:737` |

| `adminRouter` | POST | `/taxi/coupons` | `backend/src/modules/admin/admin.routes.js:742` |

| `adminRouter` | POST | `/ops/feature-flags` | `backend/src/modules/admin/admin.routes.js:743` |

| `adminRouter` | POST | `/ops/permissions-matrix` | `backend/src/modules/admin/admin.routes.js:744` |

| `adminRouter` | POST | `/ops/test-artifacts/cleanup` | `backend/src/modules/admin/admin.routes.js:749` |

| `adminRouter` | POST | `/ops/alerts/:alertId/ack` | `backend/src/modules/admin/admin.routes.js:754` |

| `adminRouter` | POST | `/ops/alerts/:alertId/assign` | `backend/src/modules/admin/admin.routes.js:759` |

| `adminRouter` | POST | `/ops/alerts/:alertId/resolve` | `backend/src/modules/admin/admin.routes.js:764` |

| `adminRouter` | POST | `/taxi/captains/:captainUserId/gifts` | `backend/src/modules/admin/admin.routes.js:769` |

| `adminRouter` | POST | `/taxi/captains/:captainUserId/warnings` | `backend/src/modules/admin/admin.routes.js:774` |

| `adminRouter` | POST | `/taxi/contests` | `backend/src/modules/admin/admin.routes.js:779` |

| `adminRouter` | POST | `/taxi/contests/:contestId/finalize` | `backend/src/modules/admin/admin.routes.js:780` |

| `adminRouter` | POST | `/social-reports/stories/:storyId/review` | `backend/src/modules/admin/admin.routes.js:785` |

| `adminRouter` | POST | `/social-reports/posts/:postId/approve-edit` | `backend/src/modules/admin/admin.routes.js:790` |

| `adminRouter` | POST | `/social-reports/stories/:storyId/approve-edit` | `backend/src/modules/admin/admin.routes.js:795` |

| `adminRouter` | POST | `/social-restrictions/users/:userId` | `backend/src/modules/admin/admin.routes.js:800` |

| `adminRouter` | POST | `/social-restrictions/:restrictionId/revoke` | `backend/src/modules/admin/admin.routes.js:805` |

| `adminRouter` | POST | `/store-activities` | `backend/src/modules/admin/admin.routes.js:810` |

| `adminRouter` | POST | `/store-activities/:activityType/catalog-templates` | `backend/src/modules/admin/admin.routes.js:811` |

| `adminRouter` | PATCH | `/social-users/:userId/account-status` | `backend/src/modules/admin/admin.routes.js:816` |

| `adminRouter` | PATCH | `/store-catalog-templates/:templateId` | `backend/src/modules/admin/admin.routes.js:821` |

| `adminRouter` | DELETE | `/store-catalog-templates/:templateId` | `backend/src/modules/admin/admin.routes.js:826` |

| `adminRouter` | PATCH | `/store-activities/:activityType` | `backend/src/modules/admin/admin.routes.js:831` |

| `adminRouter` | PATCH | `/merchants/:merchantId/profile` | `backend/src/modules/admin/admin.routes.js:836` |

| `adminRouter` | PATCH | `/residence-change-requests/:requestId/approve` | `backend/src/modules/admin/admin.routes.js:841` |

| `adminRouter` | PATCH | `/residence-change-requests/:requestId/reject` | `backend/src/modules/admin/admin.routes.js:846` |

| `adminRouter` | PATCH | `/profile-core-change-requests/:requestId/approve` | `backend/src/modules/admin/admin.routes.js:851` |

| `adminRouter` | PATCH | `/profile-core-change-requests/:requestId/reject` | `backend/src/modules/admin/admin.routes.js:856` |

| `adminRouter` | PATCH | `/taxi/coupons/:id` | `backend/src/modules/admin/admin.routes.js:861` |

| `adminRouter` | PATCH | `/taxi/captains/:captainUserId/status` | `backend/src/modules/admin/admin.routes.js:862` |

| `adminRouter` | PATCH | `/taxi/complaints/:complaintId/review` | `backend/src/modules/admin/admin.routes.js:867` |

| `adminRouter` | PATCH | `/taxi/contests/:contestId` | `backend/src/modules/admin/admin.routes.js:872` |

| `adminRouter` | PATCH | `/merchants/:merchantId/disabled` | `backend/src/modules/admin/admin.routes.js:877` |

| `adminRouter` | PATCH | `/settlements/:settlementId/approve` | `backend/src/modules/admin/admin.routes.js:882` |

| `adminRouter` | DELETE | `/ad-board/items/:itemId` | `backend/src/modules/admin/admin.routes.js:887` |

| `adminRouter` | DELETE | `/taxi/coupons/:id` | `backend/src/modules/admin/admin.routes.js:892` |

| `adminRouter` | DELETE | `/taxi/contests/:contestId` | `backend/src/modules/admin/admin.routes.js:893` |

| `assistantRouter` | GET | `/session` | `backend/src/modules/assistant/assistant.routes.js:11` |

| `assistantRouter` | POST | `/session/new` | `backend/src/modules/assistant/assistant.routes.js:12` |

| `assistantRouter` | POST | `/chat` | `backend/src/modules/assistant/assistant.routes.js:13` |

| `assistantRouter` | POST | `/ai/chat` | `backend/src/modules/assistant/assistant.routes.js:14` |

| `assistantRouter` | POST | `/draft/:token/confirm` | `backend/src/modules/assistant/assistant.routes.js:15` |

| `assistantRouter` | GET | `/profile` | `backend/src/modules/assistant/assistant.routes.js:16` |

| `assistantRouter` | POST | `/profile/home` | `backend/src/modules/assistant/assistant.routes.js:17` |

| `assistantRouter` | POST | `/recommend/jobs` | `backend/src/modules/assistant/assistant.routes.js:18` |

| `assistantRouter` | POST | `/recommend/commerce` | `backend/src/modules/assistant/assistant.routes.js:19` |

| `assistantRouter` | POST | `/ai/memory/consent` | `backend/src/modules/assistant/assistant.routes.js:21` |

| `assistantRouter` | GET | `/ai/profile` | `backend/src/modules/assistant/assistant.routes.js:22` |

| `assistantRouter` | PATCH | `/ai/profile` | `backend/src/modules/assistant/assistant.routes.js:23` |

| `assistantRouter` | GET | `/ai/conversations` | `backend/src/modules/assistant/assistant.routes.js:25` |

| `assistantRouter` | GET | `/ai/conversations/:conversationId` | `backend/src/modules/assistant/assistant.routes.js:26` |

| `assistantRouter` | GET | `/ai/memories` | `backend/src/modules/assistant/assistant.routes.js:28` |

| `assistantRouter` | POST | `/ai/memories` | `backend/src/modules/assistant/assistant.routes.js:29` |

| `assistantRouter` | DELETE | `/ai/memories` | `backend/src/modules/assistant/assistant.routes.js:30` |

| `assistantRouter` | PATCH | `/ai/memories/:memoryId` | `backend/src/modules/assistant/assistant.routes.js:31` |

| `assistantRouter` | DELETE | `/ai/memories/:memoryId` | `backend/src/modules/assistant/assistant.routes.js:32` |

| `assistantRouter` | GET | `/ai/topics` | `backend/src/modules/assistant/assistant.routes.js:34` |

| `assistantRouter` | POST | `/ai/search/app` | `backend/src/modules/assistant/assistant.routes.js:35` |

| `assistantRouter` | POST | `/ai/search/web` | `backend/src/modules/assistant/assistant.routes.js:36` |

| `authRouter` | POST | `/register` | `backend/src/modules/auth/auth.routes.js:28` |

| `authRouter` | POST | `/ocr/extract-residence-card` | `backend/src/modules/auth/auth.routes.js:30` |

| `authRouter` | POST | `/register-with-card` | `backend/src/modules/auth/auth.routes.js:35` |

| `authRouter` | POST | `/login` | `backend/src/modules/auth/auth.routes.js:43` |

| `authRouter` | POST | `/pin-reset/request` | `backend/src/modules/auth/auth.routes.js:44` |

| `authRouter` | POST | `/pin-reset/complete` | `backend/src/modules/auth/auth.routes.js:45` |

| `authRouter` | POST | `/refresh` | `backend/src/modules/auth/auth.routes.js:46` |

| `authRouter` | POST | `/session/recover` | `backend/src/modules/auth/auth.routes.js:47` |

| `authRouter` | POST | `/logout` | `backend/src/modules/auth/auth.routes.js:48` |

| `authRouter` | POST | `/logout-all` | `backend/src/modules/auth/auth.routes.js:49` |

| `authRouter` | GET | `/sessions` | `backend/src/modules/auth/auth.routes.js:50` |

| `authRouter` | PATCH | `/account` | `backend/src/modules/auth/auth.routes.js:52` |

| `authRouter` | GET | `/account/addresses` | `backend/src/modules/auth/auth.routes.js:58` |

| `authRouter` | POST | `/account/addresses` | `backend/src/modules/auth/auth.routes.js:59` |

| `authRouter` | PUT | `/account/addresses/:addressId` | `backend/src/modules/auth/auth.routes.js:60` |

| `authRouter` | PATCH | `/account/addresses/:addressId/default` | `backend/src/modules/auth/auth.routes.js:61` |

| `authRouter` | DELETE | `/account/addresses/:addressId` | `backend/src/modules/auth/auth.routes.js:66` |

| `behaviorRouter` | POST | `/events` | `backend/src/modules/behavior/behavior.routes.js:11` |

| `behaviorRouter` | GET | `/events/me` | `backend/src/modules/behavior/behavior.routes.js:12` |

| `behaviorRouter` | GET | `/insights/me` | `backend/src/modules/behavior/behavior.routes.js:13` |

| `carsRouter` | GET | `/brands` | `backend/src/modules/cars/cars.routes.js:10` |

| `carsRouter` | GET | `/models` | `backend/src/modules/cars/cars.routes.js:11` |

| `carsRouter` | GET | `/browse` | `backend/src/modules/cars/cars.routes.js:12` |

| `carsRouter` | GET | `/listings` | `backend/src/modules/cars/cars.routes.js:13` |

| `carsRouter` | GET | `/listings/:listingId` | `backend/src/modules/cars/cars.routes.js:14` |

| `carsRouter` | POST | `/smart-search` | `backend/src/modules/cars/cars.routes.js:16` |

| `carsRouter` | GET | `/entitlements` | `backend/src/modules/cars/cars.routes.js:17` |

| `carsRouter` | GET | `/workspace` | `backend/src/modules/cars/cars.routes.js:18` |

| `carsRouter` | POST | `/listings` | `backend/src/modules/cars/cars.routes.js:19` |

| `carsRouter` | PATCH | `/listings/:listingId` | `backend/src/modules/cars/cars.routes.js:20` |

| `carsRouter` | POST | `/listings/:listingId/mark-status` | `backend/src/modules/cars/cars.routes.js:21` |

| `commerceRouter` | GET | `/search/products` | `backend/src/modules/commerce/commerce.routes.js:17` |

| `commerceRouter` | POST | `/orders/:orderId/store/start-preparing` | `backend/src/modules/commerce/commerce.routes.js:24` |

| `commerceRouter` | POST | `/orders/:orderId/store/assign-courier` | `backend/src/modules/commerce/commerce.routes.js:25` |

| `commerceRouter` | POST | `/orders/:orderId/store/ready-for-pickup` | `backend/src/modules/commerce/commerce.routes.js:26` |

| `commerceRouter` | POST | `/orders/:orderId/courier/accept` | `backend/src/modules/commerce/commerce.routes.js:29` |

| `commerceRouter` | POST | `/orders/:orderId/courier/reject` | `backend/src/modules/commerce/commerce.routes.js:30` |

| `commerceRouter` | POST | `/orders/:orderId/courier/picked-up` | `backend/src/modules/commerce/commerce.routes.js:31` |

| `commerceRouter` | POST | `/orders/:orderId/courier/arrived` | `backend/src/modules/commerce/commerce.routes.js:37` |

| `commerceRouter` | POST | `/orders/:orderId/courier/delivered` | `backend/src/modules/commerce/commerce.routes.js:38` |

| `commerceRouter` | POST | `/orders/:orderId/courier/request-cancel` | `backend/src/modules/commerce/commerce.routes.js:39` |

| `commerceRouter` | GET | `/orders/:orderId/chat/messages` | `backend/src/modules/commerce/commerce.routes.js:46` |

| `commerceRouter` | POST | `/orders/:orderId/chat/messages` | `backend/src/modules/commerce/commerce.routes.js:47` |

| `commerceRouter` | POST | `/orders/:orderId/store/review-cancel-request` | `backend/src/modules/commerce/commerce.routes.js:50` |

| `commerceRouter` | POST | `/orders/:orderId/admin/review-cancel-request` | `backend/src/modules/commerce/commerce.routes.js:55` |

| `commerceRouter` | POST | `/orders/:orderId/customer/confirm-received` | `backend/src/modules/commerce/commerce.routes.js:62` |

| `commerceRouter` | GET | `/courier/dashboard` | `backend/src/modules/commerce/commerce.routes.js:65` |

| `commerceRouter` | POST | `/courier/presence` | `backend/src/modules/commerce/commerce.routes.js:66` |

| `commerceRouter` | GET | `/courier/requests` | `backend/src/modules/commerce/commerce.routes.js:67` |

| `commerceRouter` | GET | `/courier/orders` | `backend/src/modules/commerce/commerce.routes.js:68` |

| `commerceRouter` | GET | `/courier/orders/grouped-by-merchant` | `backend/src/modules/commerce/commerce.routes.js:69` |

| `commerceRouter` | GET | `/courier/reports` | `backend/src/modules/commerce/commerce.routes.js:74` |

| `commerceRouter` | GET | `/courier/earnings` | `backend/src/modules/commerce/commerce.routes.js:75` |

| `commerceRouter` | GET | `/courier/reconciliation` | `backend/src/modules/commerce/commerce.routes.js:76` |

| `commerceRouter` | GET | `/admin/courier-reconciliation` | `backend/src/modules/commerce/commerce.routes.js:77` |

| `commerceRouter` | PATCH | `/admin/courier-reconciliation/:orderId/review` | `backend/src/modules/commerce/commerce.routes.js:82` |

| `commerceRouter` | GET | `/courier/competitions` | `backend/src/modules/commerce/commerce.routes.js:88` |

| `commerceRouter` | GET | `/courier/competitions/achievements/summary` | `backend/src/modules/commerce/commerce.routes.js:89` |

| `commerceRouter` | GET | `/courier/competitions/:competitionId` | `backend/src/modules/commerce/commerce.routes.js:94` |

| `commerceRouter` | GET | `/courier/competition-progress` | `backend/src/modules/commerce/commerce.routes.js:99` |

| `commerceRouter` | GET | `/merchant/dashboard` | `backend/src/modules/commerce/commerce.routes.js:106` |

| `commerceRouter` | GET | `/merchant/kpis` | `backend/src/modules/commerce/commerce.routes.js:107` |

| `commerceRouter` | GET | `/merchant/top-products` | `backend/src/modules/commerce/commerce.routes.js:108` |

| `commerceRouter` | GET | `/merchant/top-categories` | `backend/src/modules/commerce/commerce.routes.js:109` |

| `commerceRouter` | GET | `/merchant/orders/reports` | `backend/src/modules/commerce/commerce.routes.js:110` |

| `commerceRouter` | GET | `/merchant/reviews/verified` | `backend/src/modules/commerce/commerce.routes.js:111` |

| `commerceRouter` | GET | `/merchant/customers/:customerUserId/reliability` | `backend/src/modules/commerce/commerce.routes.js:116` |

| `commerceRouter` | GET | `/merchant/couriers` | `backend/src/modules/commerce/commerce.routes.js:122` |

| `commerceRouter` | POST | `/merchant/couriers` | `backend/src/modules/commerce/commerce.routes.js:123` |

| `commerceRouter` | PATCH | `/merchant/couriers/:courierUserId` | `backend/src/modules/commerce/commerce.routes.js:124` |

| `commerceRouter` | GET | `/merchant/receivables` | `backend/src/modules/commerce/commerce.routes.js:130` |

| `commerceRouter` | GET | `/merchant/receivables/ledger` | `backend/src/modules/commerce/commerce.routes.js:131` |

| `commerceRouter` | GET | `/merchant/receivable-invoices` | `backend/src/modules/commerce/commerce.routes.js:136` |

| `commerceRouter` | POST | `/merchant/payment-requests/preview-selection` | `backend/src/modules/commerce/commerce.routes.js:141` |

| `commerceRouter` | GET | `/merchant/payment-requests` | `backend/src/modules/commerce/commerce.routes.js:146` |

| `commerceRouter` | GET | `/merchant/payment-requests/:paymentRequestId` | `backend/src/modules/commerce/commerce.routes.js:151` |

| `commerceRouter` | GET | `/merchant/payment-requests/:paymentRequestId/invoices` | `backend/src/modules/commerce/commerce.routes.js:156` |

| `commerceRouter` | POST | `/merchant/payment-requests` | `backend/src/modules/commerce/commerce.routes.js:161` |

| `commerceRouter` | PATCH | `/merchant/payment-requests/:paymentRequestId` | `backend/src/modules/commerce/commerce.routes.js:167` |

| `commerceRouter` | POST | `/merchant/payment-requests/:paymentRequestId/confirm-received` | `backend/src/modules/commerce/commerce.routes.js:173` |

| `commerceRouter` | POST | `/merchant/payment-requests/:paymentRequestId/report-issue` | `backend/src/modules/commerce/commerce.routes.js:179` |

| `commerceRouter` | GET | `/admin/merchants/receivables` | `backend/src/modules/commerce/commerce.routes.js:187` |

| `commerceRouter` | GET | `/admin/merchants/:merchantId/receivables` | `backend/src/modules/commerce/commerce.routes.js:192` |

| `commerceRouter` | PATCH | `/admin/merchants/:merchantId/billing-profile` | `backend/src/modules/commerce/commerce.routes.js:197` |

| `commerceRouter` | POST | `/admin/payment-requests/:paymentRequestId/mark-received` | `backend/src/modules/commerce/commerce.routes.js:204` |

| `commerceRouter` | GET | `/admin/payment-requests/:paymentRequestId/invoices` | `backend/src/modules/commerce/commerce.routes.js:211` |

| `commerceRouter` | POST | `/admin/payment-requests/:paymentRequestId/approve` | `backend/src/modules/commerce/commerce.routes.js:216` |

| `commerceRouter` | POST | `/admin/payment-requests/:paymentRequestId/assign` | `backend/src/modules/commerce/commerce.routes.js:223` |

| `commerceRouter` | POST | `/admin/payment-requests/:paymentRequestId/mark-paid` | `backend/src/modules/commerce/commerce.routes.js:229` |

| `commerceRouter` | POST | `/admin/payment-requests/:paymentRequestId/return-for-revision` | `backend/src/modules/commerce/commerce.routes.js:236` |

| `commerceRouter` | POST | `/admin/payment-requests/:paymentRequestId/reject` | `backend/src/modules/commerce/commerce.routes.js:242` |

| `commerceRouter` | POST | `/admin/merchants/:merchantId/app-payables/adjustment` | `backend/src/modules/commerce/commerce.routes.js:248` |

| `commerceRouter` | GET | `/admin/financial/kpis` | `backend/src/modules/commerce/commerce.routes.js:256` |

| `commerceRouter` | GET | `/admin/customer-reliability/policy` | `backend/src/modules/commerce/commerce.routes.js:261` |

| `commerceRouter` | PUT | `/admin/customer-reliability/policy` | `backend/src/modules/commerce/commerce.routes.js:266` |

| `commerceRouter` | GET | `/admin/delivery-dispatch/policy` | `backend/src/modules/commerce/commerce.routes.js:272` |

| `commerceRouter` | PUT | `/admin/delivery-dispatch/policy` | `backend/src/modules/commerce/commerce.routes.js:277` |

| `commerceRouter` | GET | `/admin/reports/sales` | `backend/src/modules/commerce/commerce.routes.js:283` |

| `commerceRouter` | GET | `/admin/reports/sales/:merchantId` | `backend/src/modules/commerce/commerce.routes.js:288` |

| `commerceRouter` | GET | `/admin/reports/collections` | `backend/src/modules/commerce/commerce.routes.js:293` |

| `commerceRouter` | GET | `/admin/reports/collections/:merchantId` | `backend/src/modules/commerce/commerce.routes.js:298` |

| `commerceRouter` | GET | `/admin/reports/receivables` | `backend/src/modules/commerce/commerce.routes.js:303` |

| `commerceRouter` | GET | `/admin/reports/receivables/:merchantId/statement` | `backend/src/modules/commerce/commerce.routes.js:308` |

| `commerceRouter` | GET | `/admin/competitions` | `backend/src/modules/commerce/commerce.routes.js:315` |

| `commerceRouter` | POST | `/admin/competitions` | `backend/src/modules/commerce/commerce.routes.js:316` |

| `commerceRouter` | GET | `/admin/competitions/:competitionId/winners` | `backend/src/modules/commerce/commerce.routes.js:317` |

| `commerceRouter` | GET | `/admin/competitions/:competitionId` | `backend/src/modules/commerce/commerce.routes.js:322` |

| `commerceRouter` | POST | `/admin/competitions/:competitionId/end` | `backend/src/modules/commerce/commerce.routes.js:327` |

| `commerceRouter` | PATCH | `/admin/competitions/:competitionId` | `backend/src/modules/commerce/commerce.routes.js:332` |

| `commerceRouter` | GET | `/admin/platform-kpis` | `backend/src/modules/commerce/commerce.routes.js:337` |

| `companyRouter` | POST | `/auth/login` | `backend/src/modules/company/company.routes.js:27` |

| `companyRouter` | GET | `/auth/bootstrap` | `backend/src/modules/company/company.routes.js:28` |

| `companyRouter` | GET | `/admin/companies` | `backend/src/modules/company/company.routes.js:31` |

| `companyRouter` | POST | `/admin/companies` | `backend/src/modules/company/company.routes.js:32` |

| `companyRouter` | PATCH | `/admin/companies/:companyId` | `backend/src/modules/company/company.routes.js:33` |

| `companyRouter` | DELETE | `/admin/companies/:companyId` | `backend/src/modules/company/company.routes.js:34` |

| `companyRouter` | POST | `/admin/companies/:companyId/branches/link` | `backend/src/modules/company/company.routes.js:35` |

| `companyRouter` | DELETE | `/admin/companies/:companyId/branches/:merchantId` | `backend/src/modules/company/company.routes.js:36` |

| `companyRouter` | GET | `/admin/branch-requests` | `backend/src/modules/company/company.routes.js:37` |

| `companyRouter` | POST | `/admin/branch-requests/:requestId/approve` | `backend/src/modules/company/company.routes.js:38` |

| `companyRouter` | POST | `/admin/branch-requests/:requestId/reject` | `backend/src/modules/company/company.routes.js:39` |

| `companyRouter` | GET | `/dashboard` | `backend/src/modules/company/company.routes.js:44` |

| `companyRouter` | GET | `/branches` | `backend/src/modules/company/company.routes.js:45` |

| `companyRouter` | GET | `/branches/:merchantId` | `backend/src/modules/company/company.routes.js:46` |

| `companyRouter` | GET | `/orders/current` | `backend/src/modules/company/company.routes.js:47` |

| `companyRouter` | PATCH | `/orders/:orderId/status` | `backend/src/modules/company/company.routes.js:48` |

| `companyRouter` | POST | `/branches/requests` | `backend/src/modules/company/company.routes.js:49` |

| `companyRouter` | GET | `/branch-requests` | `backend/src/modules/company/company.routes.js:50` |

| `companyRouter` | POST | `/products/copy` | `backend/src/modules/company/company.routes.js:51` |

| `companyRouter` | GET | `/coupons` | `backend/src/modules/company/company.routes.js:52` |

| `companyRouter` | POST | `/coupons` | `backend/src/modules/company/company.routes.js:53` |

| `companyRouter` | GET | `/campaigns` | `backend/src/modules/company/company.routes.js:54` |

| `companyRouter` | POST | `/campaigns` | `backend/src/modules/company/company.routes.js:55` |

| `companyRouter` | GET | `/inventory/overview` | `backend/src/modules/company/company.routes.js:56` |

| `companyRouter` | GET | `/inventory/branches/:merchantId` | `backend/src/modules/company/company.routes.js:57` |

| `companyRouter` | PATCH | `/inventory/branches/:merchantId/settings` | `backend/src/modules/company/company.routes.js:58` |

| `companyRouter` | PATCH | `/inventory/branches/:merchantId/items/:productId` | `backend/src/modules/company/company.routes.js:59` |

| `companyRouter` | POST | `/inventory/branches/:merchantId/daily-check` | `backend/src/modules/company/company.routes.js:60` |

| `companyRouter` | GET | `/users` | `backend/src/modules/company/company.routes.js:61` |

| `companyRouter` | POST | `/users` | `backend/src/modules/company/company.routes.js:62` |

| `companyRouter` | PATCH | `/settings/policy` | `backend/src/modules/company/company.routes.js:63` |

| `couponsRouter` | POST | `/validate` | `backend/src/modules/coupons/coupons.routes.js:10` |

| `couponsRouter` | GET | `/mine` | `backend/src/modules/coupons/coupons.routes.js:11` |

| `couponsRouter` | GET | `/popups/pending` | `backend/src/modules/coupons/coupons.routes.js:12` |

| `couponsRouter` | POST | `/:couponId/popups/ack` | `backend/src/modules/coupons/coupons.routes.js:13` |

| `couponsRouter` | GET | `/stats` | `backend/src/modules/coupons/coupons.routes.js:18` |

| `couponsRouter` | GET | `/agents` | `backend/src/modules/coupons/coupons.routes.js:23` |

| `couponsRouter` | GET | `/influencers` | `backend/src/modules/coupons/coupons.routes.js:29` |

| `couponsRouter` | POST | `/influencers` | `backend/src/modules/coupons/coupons.routes.js:35` |

| `couponsRouter` | GET | `/influencers/:influencerId/referrals` | `backend/src/modules/coupons/coupons.routes.js:41` |

| `couponsRouter` | PATCH | `/influencers/:influencerId/active` | `backend/src/modules/coupons/coupons.routes.js:47` |

| `couponsRouter` | POST | `/influencers/:influencerId/coupons` | `backend/src/modules/coupons/coupons.routes.js:53` |

| `couponsRouter` | GET | `/:couponId/redemptions` | `backend/src/modules/coupons/coupons.routes.js:59` |

| `couponsRouter` | GET | `/` | `backend/src/modules/coupons/coupons.routes.js:65` |

| `couponsRouter` | POST | `/` | `backend/src/modules/coupons/coupons.routes.js:66` |

| `couponsRouter` | PATCH | `/:couponId/active` | `backend/src/modules/coupons/coupons.routes.js:67` |

| `couponsRouter` | PATCH | `/:couponId/discount` | `backend/src/modules/coupons/coupons.routes.js:68` |

| `couponsRouter` | DELETE | `/:couponId` | `backend/src/modules/coupons/coupons.routes.js:74` |

| `deliveryRouter` | POST | `/register` | `backend/src/modules/delivery/delivery.routes.js:22` |

| `deliveryRouter` | GET | `/orders/:orderId(\\d+)` | `backend/src/modules/delivery/delivery.routes.js:36` |

| `deliveryRouter` | GET | `/orders/current` | `backend/src/modules/delivery/delivery.routes.js:38` |

| `deliveryRouter` | GET | `/orders/history` | `backend/src/modules/delivery/delivery.routes.js:39` |

| `deliveryRouter` | GET | `/orders/:orderId(\\d+)/revisions` | `backend/src/modules/delivery/delivery.routes.js:40` |

| `deliveryRouter` | PATCH | `/orders/:orderId/claim` | `backend/src/modules/delivery/delivery.routes.js:41` |

| `deliveryRouter` | PATCH | `/orders/:orderId/start` | `backend/src/modules/delivery/delivery.routes.js:42` |

| `deliveryRouter` | PATCH | `/orders/:orderId/arrived` | `backend/src/modules/delivery/delivery.routes.js:43` |

| `deliveryRouter` | PATCH | `/orders/:orderId/delivered` | `backend/src/modules/delivery/delivery.routes.js:44` |

| `deliveryRouter` | GET | `/end-day/readiness` | `backend/src/modules/delivery/delivery.routes.js:45` |

| `deliveryRouter` | POST | `/end-day` | `backend/src/modules/delivery/delivery.routes.js:46` |

| `deliveryRouter` | GET | `/analytics` | `backend/src/modules/delivery/delivery.routes.js:47` |

| `deliveryRouter` | GET | `/earnings` | `backend/src/modules/delivery/delivery.routes.js:48` |

| `deliveryRouter` | GET | `/ratings` | `backend/src/modules/delivery/delivery.routes.js:49` |

| `deliveryRouter` | GET | `/delivery-jobs/current` | `backend/src/modules/delivery/delivery.routes.js:53` |

| `deliveryRouter` | GET | `/delivery-jobs/history` | `backend/src/modules/delivery/delivery.routes.js:54` |

| `deliveryRouter` | GET | `/delivery-jobs` | `backend/src/modules/delivery/delivery.routes.js:55` |

| `deliveryRouter` | GET | `/delivery-jobs/:deliveryJobId(\\d+)` | `backend/src/modules/delivery/delivery.routes.js:56` |

| `deliveryRouter` | POST | `/delivery-jobs/:deliveryJobId(\\d+)/acknowledge` | `backend/src/modules/delivery/delivery.routes.js:57` |

| `deliveryRouter` | POST | `/delivery-jobs/:deliveryJobId(\\d+)/heading-to-pickups` | `backend/src/modules/delivery/delivery.routes.js:58` |

| `deliveryRouter` | POST | `/delivery-jobs/:deliveryJobId(\\d+)/stops/:stopId(\\d+)/arrived` | `backend/src/modules/delivery/delivery.routes.js:59` |

| `deliveryRouter` | POST | `/delivery-jobs/:deliveryJobId(\\d+)/stops/:stopId(\\d+)/collected` | `backend/src/modules/delivery/delivery.routes.js:60` |

| `deliveryRouter` | POST | `/delivery-jobs/:deliveryJobId(\\d+)/heading-to-customer` | `backend/src/modules/delivery/delivery.routes.js:65` |

| `deliveryRouter` | POST | `/delivery-jobs/:deliveryJobId(\\d+)/delivered` | `backend/src/modules/delivery/delivery.routes.js:66` |

| `staffRouter` | GET | `/attendance/status` | `backend/src/modules/employees/staff.routes.js:12` |

| `staffRouter` | POST | `/attendance/check-in` | `backend/src/modules/employees/staff.routes.js:13` |

| `staffRouter` | POST | `/attendance/check-out` | `backend/src/modules/employees/staff.routes.js:14` |

| `staffRouter` | GET | `/attendance/mine` | `backend/src/modules/employees/staff.routes.js:15` |

| `staffRouter` | POST | `/expenses` | `backend/src/modules/employees/staff.routes.js:17` |

| `staffRouter` | GET | `/expenses/mine` | `backend/src/modules/employees/staff.routes.js:18` |

| `staffRouter` | GET | `/payslips/mine` | `backend/src/modules/employees/staff.routes.js:20` |

| `staffRouter` | POST | `/payslips/:runId/acknowledge` | `backend/src/modules/employees/staff.routes.js:21` |

| `staffRouter` | POST | `/reviews/:period/objection` | `backend/src/modules/employees/staff.routes.js:23` |

| `staffRouter` | GET | `/coupon/earnings` | `backend/src/modules/employees/staff.routes.js:27` |

| `feedRouter` | POST | `/media/stream/webhook` | `backend/src/modules/feed/feed.routes.js:14` |

| `feedRouter` | POST | `/chats/calls/decline` | `backend/src/modules/feed/feed.routes.js:17` |

| `feedRouter` | GET | `/reels/:reelId(\\d+)` | `backend/src/modules/feed/feed.routes.js:26` |

| `feedRouter` | GET | `/reels/explore` | `backend/src/modules/feed/feed.routes.js:27` |

| `feedRouter` | POST | `/reels/:reelId(\\d+)/view` | `backend/src/modules/feed/feed.routes.js:28` |

| `feedRouter` | GET | `/posts` | `backend/src/modules/feed/feed.routes.js:44` |

| `feedRouter` | GET | `/posts/:postId(\\d+)` | `backend/src/modules/feed/feed.routes.js:45` |

| `feedRouter` | GET | `/stories` | `backend/src/modules/feed/feed.routes.js:46` |

| `feedRouter` | GET | `/stories/:storyId(\\d+)` | `backend/src/modules/feed/feed.routes.js:47` |

| `feedRouter` | GET | `/explore` | `backend/src/modules/feed/feed.routes.js:48` |

| `feedRouter` | GET | `/trending` | `backend/src/modules/feed/feed.routes.js:49` |

| `feedRouter` | GET | `/users/suggested` | `backend/src/modules/feed/feed.routes.js:50` |

| `feedRouter` | GET | `/search` | `backend/src/modules/feed/feed.routes.js:51` |

| `feedRouter` | GET | `/hashtags/trending` | `backend/src/modules/feed/feed.routes.js:52` |

| `feedRouter` | GET | `/hashtags/suggest` | `backend/src/modules/feed/feed.routes.js:57` |

| `feedRouter` | GET | `/hashtags/:tag` | `backend/src/modules/feed/feed.routes.js:58` |

| `feedRouter` | GET | `/capabilities` | `backend/src/modules/feed/feed.routes.js:62` |

| `feedRouter` | POST | `/media/stream/upload-session` | `backend/src/modules/feed/feed.routes.js:63` |

| `feedRouter` | POST | `/media/stream/upload-session/:assetId/cancel` | `backend/src/modules/feed/feed.routes.js:64` |

| `feedRouter` | GET | `/media/assets/:assetId` | `backend/src/modules/feed/feed.routes.js:68` |

| `feedRouter` | GET | `/media/assets/:assetId/diagnostics` | `backend/src/modules/feed/feed.routes.js:69` |

| `feedRouter` | GET | `/mentions/users` | `backend/src/modules/feed/feed.routes.js:76` |

| `feedRouter` | GET | `/users/search` | `backend/src/modules/feed/feed.routes.js:77` |

| `feedRouter` | GET | `/communities/scopes/me` | `backend/src/modules/feed/feed.routes.js:78` |

| `feedRouter` | GET | `/communities/:scopeType/:scopeCode/feed` | `backend/src/modules/feed/feed.routes.js:79` |

| `feedRouter` | GET | `/communities/:scopeType/:scopeCode/announcements` | `backend/src/modules/feed/feed.routes.js:80` |

| `feedRouter` | POST | `/communities/:scopeType/:scopeCode/announcements` | `backend/src/modules/feed/feed.routes.js:84` |

| `feedRouter` | GET | `/communities/:scopeType/:scopeCode/chat/messages` | `backend/src/modules/feed/feed.routes.js:88` |

| `feedRouter` | GET | `/communities/:scopeType/:scopeCode/chat/messages/search` | `backend/src/modules/feed/feed.routes.js:92` |

| `feedRouter` | POST | `/communities/:scopeType/:scopeCode/chat/messages` | `backend/src/modules/feed/feed.routes.js:96` |

| `feedRouter` | POST | `/communities/:scopeType/:scopeCode/chat/typing` | `backend/src/modules/feed/feed.routes.js:101` |

| `feedRouter` | PATCH | `/communities/:scopeType/:scopeCode/chat/messages/:messageId` | `backend/src/modules/feed/feed.routes.js:105` |

| `feedRouter` | DELETE | `/communities/:scopeType/:scopeCode/chat/messages/:messageId` | `backend/src/modules/feed/feed.routes.js:109` |

| `feedRouter` | POST | `/communities/:scopeType/:scopeCode/chat/messages/:messageId/reaction` | `backend/src/modules/feed/feed.routes.js:113` |

| `feedRouter` | PATCH | `/communities/:scopeType/:scopeCode/chat/lock` | `backend/src/modules/feed/feed.routes.js:117` |

| `feedRouter` | POST | `/communities/:scopeType/:scopeCode/chat/ban` | `backend/src/modules/feed/feed.routes.js:121` |

| `feedRouter` | GET | `/communities/:scopeType/:scopeCode/chat/users` | `backend/src/modules/feed/feed.routes.js:125` |

| `feedRouter` | DELETE | `/communities/:scopeType/:scopeCode/chat/ban/:userId` | `backend/src/modules/feed/feed.routes.js:129` |

| `feedRouter` | POST | `/communities/:scopeType/:scopeCode/members/remove` | `backend/src/modules/feed/feed.routes.js:133` |

| `feedRouter` | DELETE | `/communities/:scopeType/:scopeCode/members/remove/:userId` | `backend/src/modules/feed/feed.routes.js:137` |

| `feedRouter` | GET | `/communities/:scopeType/:scopeCode/bills` | `backend/src/modules/feed/feed.routes.js:141` |

| `feedRouter` | POST | `/communities/:scopeType/:scopeCode/bills` | `backend/src/modules/feed/feed.routes.js:142` |

| `feedRouter` | GET | `/communities/:scopeType/:scopeCode/managers` | `backend/src/modules/feed/feed.routes.js:147` |

| `feedRouter` | GET | `/communities/:scopeType/:scopeCode/users/search` | `backend/src/modules/feed/feed.routes.js:151` |

| `feedRouter` | POST | `/communities/:scopeType/:scopeCode/managers` | `backend/src/modules/feed/feed.routes.js:155` |

| `feedRouter` | DELETE | `/communities/:scopeType/:scopeCode/managers/:userId` | `backend/src/modules/feed/feed.routes.js:159` |

| `feedRouter` | GET | `/users/:userId/profile` | `backend/src/modules/feed/feed.routes.js:163` |

| `feedRouter` | POST | `/users/:userId/report` | `backend/src/modules/feed/feed.routes.js:164` |

| `feedRouter` | PATCH | `/users/:userId/notification-preference` | `backend/src/modules/feed/feed.routes.js:165` |

| `feedRouter` | POST | `/users/:userId/super-admin/action` | `backend/src/modules/feed/feed.routes.js:169` |

| `feedRouter` | GET | `/users/:userId/followers` | `backend/src/modules/feed/feed.routes.js:170` |

| `feedRouter` | GET | `/users/:userId/following` | `backend/src/modules/feed/feed.routes.js:171` |

| `feedRouter` | GET | `/users/:userId/friends` | `backend/src/modules/feed/feed.routes.js:172` |

| `feedRouter` | GET | `/users/:userId/posts` | `backend/src/modules/feed/feed.routes.js:173` |

| `feedRouter` | GET | `/users/:userId/liked-posts` | `backend/src/modules/feed/feed.routes.js:174` |

| `feedRouter` | GET | `/users/:userId/commented-posts` | `backend/src/modules/feed/feed.routes.js:175` |

| `feedRouter` | GET | `/users/:userId/highlights` | `backend/src/modules/feed/feed.routes.js:176` |

| `feedRouter` | GET | `/users/:userId/relation` | `backend/src/modules/feed/feed.routes.js:177` |

| `feedRouter` | POST | `/users/:userId/relation/request` | `backend/src/modules/feed/feed.routes.js:178` |

| `feedRouter` | POST | `/users/:userId/relation/accept` | `backend/src/modules/feed/feed.routes.js:179` |

| `feedRouter` | POST | `/users/:userId/relation/reject` | `backend/src/modules/feed/feed.routes.js:180` |

| `feedRouter` | POST | `/users/:userId/relation/cancel` | `backend/src/modules/feed/feed.routes.js:181` |

| `feedRouter` | POST | `/users/:userId/relation/remove` | `backend/src/modules/feed/feed.routes.js:182` |

| `feedRouter` | POST | `/users/:userId/relation/block` | `backend/src/modules/feed/feed.routes.js:183` |

| `feedRouter` | POST | `/users/:userId/relation/unblock` | `backend/src/modules/feed/feed.routes.js:184` |

| `feedRouter` | GET | `/relations/incoming` | `backend/src/modules/feed/feed.routes.js:185` |

| `feedRouter` | GET | `/relations/outgoing` | `backend/src/modules/feed/feed.routes.js:186` |

| `feedRouter` | PATCH | `/profile/me` | `backend/src/modules/feed/feed.routes.js:187` |

| `feedRouter` | GET | `/profile/me/username/check` | `backend/src/modules/feed/feed.routes.js:188` |

| `feedRouter` | PATCH | `/profile/me/username` | `backend/src/modules/feed/feed.routes.js:189` |

| `feedRouter` | GET | `/profile/me/residence-change` | `backend/src/modules/feed/feed.routes.js:190` |

| `feedRouter` | POST | `/profile/me/residence-change` | `backend/src/modules/feed/feed.routes.js:191` |

| `feedRouter` | POST | `/profile/me/residence-change/:requestId/cancel` | `backend/src/modules/feed/feed.routes.js:196` |

| `feedRouter` | GET | `/profile/me/social-restrictions` | `backend/src/modules/feed/feed.routes.js:200` |

| `feedRouter` | GET | `/profile/me/reported-posts` | `backend/src/modules/feed/feed.routes.js:204` |

| `feedRouter` | GET | `/profile/me/reported-stories` | `backend/src/modules/feed/feed.routes.js:205` |

| `feedRouter` | GET | `/archive/posts` | `backend/src/modules/feed/feed.routes.js:206` |

| `feedRouter` | GET | `/saved` | `backend/src/modules/feed/feed.routes.js:207` |

| `feedRouter` | GET | `/saved/collections` | `backend/src/modules/feed/feed.routes.js:208` |

| `feedRouter` | POST | `/saved/collections` | `backend/src/modules/feed/feed.routes.js:209` |

| `feedRouter` | PATCH | `/saved/collections/:collectionId` | `backend/src/modules/feed/feed.routes.js:210` |

| `feedRouter` | DELETE | `/saved/collections/:collectionId` | `backend/src/modules/feed/feed.routes.js:211` |

| `feedRouter` | POST | `/saved/toggle` | `backend/src/modules/feed/feed.routes.js:212` |

| `feedRouter` | POST | `/posts` | `backend/src/modules/feed/feed.routes.js:213` |

| `feedRouter` | PATCH | `/posts/:postId/resubmit` | `backend/src/modules/feed/feed.routes.js:221` |

| `feedRouter` | POST | `/posts/:postId/archive` | `backend/src/modules/feed/feed.routes.js:226` |

| `feedRouter` | POST | `/posts/:postId/restore` | `backend/src/modules/feed/feed.routes.js:227` |

| `feedRouter` | DELETE | `/posts/:postId` | `backend/src/modules/feed/feed.routes.js:228` |

| `feedRouter` | POST | `/posts/:postId/like` | `backend/src/modules/feed/feed.routes.js:229` |

| `feedRouter` | GET | `/posts/:postId/likes` | `backend/src/modules/feed/feed.routes.js:230` |

| `feedRouter` | GET | `/posts/:postId/comments` | `backend/src/modules/feed/feed.routes.js:231` |

| `feedRouter` | POST | `/posts/:postId/comments` | `backend/src/modules/feed/feed.routes.js:232` |

| `feedRouter` | PATCH | `/posts/:postId/comments/:commentId` | `backend/src/modules/feed/feed.routes.js:233` |

| `feedRouter` | DELETE | `/posts/:postId/comments/:commentId` | `backend/src/modules/feed/feed.routes.js:234` |

| `feedRouter` | POST | `/posts/:postId/comments/:commentId/like` | `backend/src/modules/feed/feed.routes.js:235` |

| `feedRouter` | POST | `/posts/:postId/report` | `backend/src/modules/feed/feed.routes.js:236` |

| `feedRouter` | GET | `/stories/archive/me` | `backend/src/modules/feed/feed.routes.js:238` |

| `feedRouter` | POST | `/stories` | `backend/src/modules/feed/feed.routes.js:239` |

| `feedRouter` | POST | `/stories/:storyId/archive` | `backend/src/modules/feed/feed.routes.js:240` |

| `feedRouter` | POST | `/stories/:storyId/restore` | `backend/src/modules/feed/feed.routes.js:241` |

| `feedRouter` | POST | `/stories/:storyId/view` | `backend/src/modules/feed/feed.routes.js:242` |

| `feedRouter` | POST | `/stories/:storyId/like` | `backend/src/modules/feed/feed.routes.js:243` |

| `feedRouter` | GET | `/stories/:storyId/comments` | `backend/src/modules/feed/feed.routes.js:244` |

| `feedRouter` | POST | `/stories/:storyId/comments` | `backend/src/modules/feed/feed.routes.js:245` |

| `feedRouter` | POST | `/stories/:storyId/report` | `backend/src/modules/feed/feed.routes.js:246` |

| `feedRouter` | POST | `/stories/:storyId/highlight` | `backend/src/modules/feed/feed.routes.js:247` |

| `feedRouter` | DELETE | `/highlights/:highlightId` | `backend/src/modules/feed/feed.routes.js:248` |

| `feedRouter` | GET | `/merchants` | `backend/src/modules/feed/feed.routes.js:249` |

| `feedRouter` | GET | `/share/recipients` | `backend/src/modules/feed/feed.routes.js:250` |

| `feedRouter` | GET | `/profiles/:userId/insights` | `backend/src/modules/feed/feed.routes.js:251` |

| `feedRouter` | GET | `/profiles/:userId/reels` | `backend/src/modules/feed/feed.routes.js:252` |

| `feedRouter` | GET | `/profiles/:userId/tagged` | `backend/src/modules/feed/feed.routes.js:253` |

| `feedRouter` | POST | `/reels` | `backend/src/modules/feed/feed.routes.js:254` |

| `feedRouter` | GET | `/chats/threads` | `backend/src/modules/feed/feed.routes.js:256` |

| `feedRouter` | POST | `/chats/threads` | `backend/src/modules/feed/feed.routes.js:257` |

| `feedRouter` | POST | `/marketplace/contact` | `backend/src/modules/feed/feed.routes.js:258` |

| `feedRouter` | DELETE | `/chats/threads/:threadId` | `backend/src/modules/feed/feed.routes.js:259` |

| `feedRouter` | GET | `/chats/threads/:threadId/group` | `backend/src/modules/feed/feed.routes.js:260` |

| `feedRouter` | PATCH | `/chats/threads/:threadId/group` | `backend/src/modules/feed/feed.routes.js:261` |

| `feedRouter` | POST | `/chats/threads/:threadId/group/members` | `backend/src/modules/feed/feed.routes.js:262` |

| `feedRouter` | DELETE | `/chats/threads/:threadId/group/members/:userId` | `backend/src/modules/feed/feed.routes.js:266` |

| `feedRouter` | PATCH | `/chats/threads/:threadId/group/members/:userId/role` | `backend/src/modules/feed/feed.routes.js:270` |

| `feedRouter` | POST | `/chats/threads/:threadId/group/leave` | `backend/src/modules/feed/feed.routes.js:274` |

| `feedRouter` | GET | `/chats/requests` | `backend/src/modules/feed/feed.routes.js:275` |

| `feedRouter` | GET | `/chats/privacy/quality-review-consent` | `backend/src/modules/feed/feed.routes.js:276` |

| `feedRouter` | PATCH | `/chats/privacy/quality-review-consent` | `backend/src/modules/feed/feed.routes.js:280` |

| `feedRouter` | GET | `/admin/chats/threads` | `backend/src/modules/feed/feed.routes.js:284` |

| `feedRouter` | GET | `/admin/chats/threads/:threadId/messages` | `backend/src/modules/feed/feed.routes.js:285` |

| `feedRouter` | GET | `/admin/chats/community/:scopeType/:scopeCode/messages` | `backend/src/modules/feed/feed.routes.js:289` |

| `feedRouter` | GET | `/chats/threads/:threadId/messages/search` | `backend/src/modules/feed/feed.routes.js:293` |

| `feedRouter` | GET | `/chats/threads/:threadId/messages/scheduled` | `backend/src/modules/feed/feed.routes.js:297` |

| `feedRouter` | POST | `/chats/threads/:threadId/messages/scheduled` | `backend/src/modules/feed/feed.routes.js:301` |

| `feedRouter` | DELETE | `/chats/threads/:threadId/messages/scheduled/:scheduledMessageId` | `backend/src/modules/feed/feed.routes.js:306` |

| `feedRouter` | GET | `/chats/threads/:threadId/messages` | `backend/src/modules/feed/feed.routes.js:310` |

| `feedRouter` | POST | `/chats/threads/:threadId/messages` | `backend/src/modules/feed/feed.routes.js:311` |

| `feedRouter` | PATCH | `/chats/threads/:threadId/messages/:messageId` | `backend/src/modules/feed/feed.routes.js:316` |

| `feedRouter` | POST | `/chats/threads/:threadId/messages/:messageId/translate` | `backend/src/modules/feed/feed.routes.js:320` |

| `feedRouter` | DELETE | `/chats/threads/:threadId/messages/:messageId` | `backend/src/modules/feed/feed.routes.js:324` |

| `feedRouter` | POST | `/chats/threads/:threadId/messages/:messageId/reaction` | `backend/src/modules/feed/feed.routes.js:328` |

| `feedRouter` | POST | `/chats/requests/:threadId/accept` | `backend/src/modules/feed/feed.routes.js:332` |

| `feedRouter` | POST | `/chats/requests/:threadId/reject` | `backend/src/modules/feed/feed.routes.js:333` |

| `feedRouter` | POST | `/chats/requests/:threadId/block` | `backend/src/modules/feed/feed.routes.js:334` |

| `feedRouter` | GET | `/chats/threads/:threadId/call` | `backend/src/modules/feed/feed.routes.js:335` |

| `feedRouter` | POST | `/chats/threads/:threadId/call/start` | `backend/src/modules/feed/feed.routes.js:336` |

| `feedRouter` | POST | `/chats/threads/:threadId/call/voice-token` | `backend/src/modules/feed/feed.routes.js:337` |

| `feedRouter` | POST | `/chats/threads/:threadId/call/signal` | `backend/src/modules/feed/feed.routes.js:338` |

| `feedRouter` | POST | `/chats/threads/:threadId/call/end` | `backend/src/modules/feed/feed.routes.js:339` |

| `feedRouter` | GET | `/chats/calls` | `backend/src/modules/feed/feed.routes.js:340` |

| `feedRouter` | GET | `/stickers` | `backend/src/modules/feed/feed.routes.js:341` |

| `feedRouter` | GET | `/gif/search` | `backend/src/modules/feed/feed.routes.js:342` |

| `feedRouter` | GET | `/chats/threads/:threadId/media` | `backend/src/modules/feed/feed.routes.js:343` |

| `feedRouter` | PATCH | `/chats/threads/:threadId/read` | `backend/src/modules/feed/feed.routes.js:344` |

| `feedRouter` | POST | `/chats/threads/:threadId/typing` | `backend/src/modules/feed/feed.routes.js:345` |

| `feedRouter` | PATCH | `/chats/threads/:threadId/mute` | `backend/src/modules/feed/feed.routes.js:346` |

| `feedRouter` | PATCH | `/chats/threads/:threadId/pin` | `backend/src/modules/feed/feed.routes.js:347` |

| `feedRouter` | PATCH | `/chats/threads/:threadId/theme` | `backend/src/modules/feed/feed.routes.js:348` |

| `feedRouter` | POST | `/chats/threads/:threadId/messages/:messageId/pin` | `backend/src/modules/feed/feed.routes.js:349` |

| `feedRouter` | DELETE | `/chats/threads/:threadId/messages/:messageId/pin` | `backend/src/modules/feed/feed.routes.js:353` |

| `gamesRouter` | GET | `/status` | `backend/src/modules/games/games.routes.js:27` |

| `gamesRouter` | POST | `/rooms` | `backend/src/modules/games/games.routes.js:28` |

| `gamesRouter` | POST | `/rooms/join` | `backend/src/modules/games/games.routes.js:29` |

| `gamesRouter` | GET | `/rooms/:roomId` | `backend/src/modules/games/games.routes.js:30` |

| `gamesRouter` | POST | `/rooms/:roomId/ready` | `backend/src/modules/games/games.routes.js:31` |

| `gamesRouter` | POST | `/rooms/:roomId/start` | `backend/src/modules/games/games.routes.js:32` |

| `gamesRouter` | POST | `/rooms/:roomId/attempt` | `backend/src/modules/games/games.routes.js:33` |

| `gamesRouter` | POST | `/rooms/:roomId/hint` | `backend/src/modules/games/games.routes.js:34` |

| `gamesRouter` | POST | `/rooms/:roomId/proposals` | `backend/src/modules/games/games.routes.js:35` |

| `gamesRouter` | POST | `/rooms/:roomId/proposals/:proposalId/vote` | `backend/src/modules/games/games.routes.js:36` |

| `gamesRouter` | POST | `/rooms/:roomId/messages` | `backend/src/modules/games/games.routes.js:37` |

| `gamesRouter` | POST | `/rooms/:roomId/heartbeat` | `backend/src/modules/games/games.routes.js:38` |

| `gamesRouter` | POST | `/rooms/:roomId/voice-token` | `backend/src/modules/games/games.routes.js:39` |

| `gamesRouter` | POST | `/rooms/:roomId/leave` | `backend/src/modules/games/games.routes.js:40` |

| `gamesRouter` | POST | `/rooms/:roomId/continue-solo` | `backend/src/modules/games/games.routes.js:41` |

| `gamesRouter` | GET | `/history` | `backend/src/modules/games/games.routes.js:42` |

| `gamesRouter` | POST | `/sessions/:sessionId/reward` | `backend/src/modules/games/games.routes.js:43` |

| `gamesRouter` | POST | `/mafia/rooms` | `backend/src/modules/games/games.routes.js:47` |

| `gamesRouter` | POST | `/mafia/rooms/join` | `backend/src/modules/games/games.routes.js:48` |

| `gamesRouter` | GET | `/mafia/rooms/:roomId` | `backend/src/modules/games/games.routes.js:49` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/ready` | `backend/src/modules/games/games.routes.js:50` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/start` | `backend/src/modules/games/games.routes.js:51` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/acknowledge-role` | `backend/src/modules/games/games.routes.js:52` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/actions` | `backend/src/modules/games/games.routes.js:53` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/advance` | `backend/src/modules/games/games.routes.js:54` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/messages` | `backend/src/modules/games/games.routes.js:55` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/interactions` | `backend/src/modules/games/games.routes.js:56` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/reports` | `backend/src/modules/games/games.routes.js:57` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/heartbeat` | `backend/src/modules/games/games.routes.js:58` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/voice-token` | `backend/src/modules/games/games.routes.js:59` |

| `gamesRouter` | DELETE | `/mafia/rooms/:roomId/players/:playerId` | `backend/src/modules/games/games.routes.js:60` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/close` | `backend/src/modules/games/games.routes.js:61` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/reactivate` | `backend/src/modules/games/games.routes.js:62` |

| `gamesRouter` | POST | `/mafia/rooms/:roomId/leave` | `backend/src/modules/games/games.routes.js:63` |

| `gamesRouter` | GET | `/mafia/history` | `backend/src/modules/games/games.routes.js:64` |

| `gamesRouter` | GET | `/admin/mafia-reports` | `backend/src/modules/games/games.routes.js:65` |

| `gamesRouter` | PATCH | `/admin/mafia-reports/:reportId/review` | `backend/src/modules/games/games.routes.js:70` |

| `gamesRouter` | GET | `/admin/overview` | `backend/src/modules/games/games.routes.js:75` |

| `gamesRouter` | PATCH | `/admin/campaign` | `backend/src/modules/games/games.routes.js:80` |

| `gamesRouter` | GET | `/knowledge/events` | `backend/src/modules/games/games.routes.js:86` |

| `gamesRouter` | POST | `/knowledge/duels` | `backend/src/modules/games/games.routes.js:87` |

| `gamesRouter` | POST | `/knowledge/rooms/lookup` | `backend/src/modules/games/games.routes.js:88` |

| `gamesRouter` | GET | `/knowledge/rooms/:eventId` | `backend/src/modules/games/games.routes.js:89` |

| `gamesRouter` | POST | `/knowledge/rooms/:eventId/seats` | `backend/src/modules/games/games.routes.js:90` |

| `gamesRouter` | POST | `/knowledge/rooms/:eventId/close` | `backend/src/modules/games/games.routes.js:91` |

| `gamesRouter` | POST | `/knowledge/rooms/:eventId/reactivate` | `backend/src/modules/games/games.routes.js:92` |

| `gamesRouter` | POST | `/knowledge/teams` | `backend/src/modules/games/games.routes.js:93` |

| `gamesRouter` | POST | `/knowledge/teams/join` | `backend/src/modules/games/games.routes.js:94` |

| `gamesRouter` | GET | `/knowledge/events/:eventId/matches` | `backend/src/modules/games/games.routes.js:95` |

| `gamesRouter` | GET | `/knowledge/events/:eventId/bracket` | `backend/src/modules/games/games.routes.js:96` |

| `gamesRouter` | POST | `/knowledge/events/:eventId/leave-seat` | `backend/src/modules/games/games.routes.js:97` |

| `gamesRouter` | GET | `/knowledge/matches/:matchId` | `backend/src/modules/games/games.routes.js:98` |

| `gamesRouter` | POST | `/knowledge/matches/:matchId/answers` | `backend/src/modules/games/games.routes.js:99` |

| `gamesRouter` | GET | `/knowledge/matches/:matchId/attempts/:key` | `backend/src/modules/games/games.routes.js:100` |

| `gamesRouter` | POST | `/knowledge/matches/:matchId/chat` | `backend/src/modules/games/games.routes.js:101` |

| `gamesRouter` | POST | `/knowledge/matches/:matchId/chat-consent` | `backend/src/modules/games/games.routes.js:102` |

| `gamesRouter` | POST | `/knowledge/matches/:matchId/reactions` | `backend/src/modules/games/games.routes.js:103` |

| `gamesRouter` | POST | `/knowledge/matches/:matchId/voice-token` | `backend/src/modules/games/games.routes.js:104` |

| `gamesRouter` | GET | `/admin/knowledge/overview` | `backend/src/modules/games/games.routes.js:105` |

| `gamesRouter` | GET | `/admin/knowledge/questions` | `backend/src/modules/games/games.routes.js:110` |

| `gamesRouter` | POST | `/admin/knowledge/questions` | `backend/src/modules/games/games.routes.js:115` |

| `gamesRouter` | PATCH | `/admin/knowledge/questions/:questionId` | `backend/src/modules/games/games.routes.js:120` |

| `gamesRouter` | POST | `/admin/knowledge/events` | `backend/src/modules/games/games.routes.js:125` |

| `gamesRouter` | POST | `/admin/knowledge/events/:eventId/start` | `backend/src/modules/games/games.routes.js:130` |

| `guidesRouter` | GET | `/` | `backend/src/modules/guides/guides.routes.js:9` |

| `hrRouter` | GET | `/dashboard` | `backend/src/modules/hr/hr.routes.js:10` |

| `hrRouter` | GET | `/employees` | `backend/src/modules/hr/hr.routes.js:11` |

| `hrRouter` | POST | `/employees/invite` | `backend/src/modules/hr/hr.routes.js:12` |

| `hrRouter` | POST | `/employees/upsert` | `backend/src/modules/hr/hr.routes.js:13` |

| `hrRouter` | GET | `/employees/activity-log` | `backend/src/modules/hr/hr.routes.js:14` |

| `hrRouter` | GET | `/attendance` | `backend/src/modules/hr/hr.routes.js:16` |

| `hrRouter` | POST | `/attendance/upsert` | `backend/src/modules/hr/hr.routes.js:17` |

| `hrRouter` | POST | `/attendance/check-in` | `backend/src/modules/hr/hr.routes.js:18` |

| `hrRouter` | POST | `/attendance/check-out` | `backend/src/modules/hr/hr.routes.js:19` |

| `hrRouter` | POST | `/payroll/batches/build` | `backend/src/modules/hr/hr.routes.js:21` |

| `hrRouter` | GET | `/payroll/batches` | `backend/src/modules/hr/hr.routes.js:22` |

| `hrRouter` | GET | `/payroll/batches/:batchId` | `backend/src/modules/hr/hr.routes.js:23` |

| `hrRouter` | POST | `/payroll/batches/:batchId/submit` | `backend/src/modules/hr/hr.routes.js:24` |

| `hrRouter` | POST | `/payroll/batches/:batchId/close` | `backend/src/modules/hr/hr.routes.js:25` |

| `hrRouter` | GET | `/leave-requests` | `backend/src/modules/hr/hr.routes.js:27` |

| `hrRouter` | POST | `/leave-requests` | `backend/src/modules/hr/hr.routes.js:28` |

| `hrRouter` | POST | `/leave-requests/:leaveId/decide` | `backend/src/modules/hr/hr.routes.js:29` |

| `hrRouter` | GET | `/salary-actions` | `backend/src/modules/hr/hr.routes.js:31` |

| `hrRouter` | POST | `/salary-actions` | `backend/src/modules/hr/hr.routes.js:32` |

| `hrRouter` | POST | `/salary-actions/:actionId/status` | `backend/src/modules/hr/hr.routes.js:33` |

| `hrRouter` | GET | `/archive/attendance` | `backend/src/modules/hr/hr.routes.js:35` |

| `hrRouter` | GET | `/my/profiles` | `backend/src/modules/hr/hr.routes.js:37` |

| `hrRouter` | GET | `/my/attendance` | `backend/src/modules/hr/hr.routes.js:38` |

| `hrRouter` | GET | `/my/leave-requests` | `backend/src/modules/hr/hr.routes.js:39` |

| `hrRouter` | POST | `/my/leave-requests` | `backend/src/modules/hr/hr.routes.js:40` |

| `hrRouter` | GET | `/my/advance-requests` | `backend/src/modules/hr/hr.routes.js:41` |

| `hrRouter` | POST | `/my/advance-requests` | `backend/src/modules/hr/hr.routes.js:42` |

| `hrRouter` | GET | `/advance-requests` | `backend/src/modules/hr/hr.routes.js:44` |

| `hrRouter` | POST | `/advance-requests/:requestId/decide` | `backend/src/modules/hr/hr.routes.js:45` |

| `jobsRouter` | GET | `/filters/meta` | `backend/src/modules/jobs/jobs.routes.js:10` |

| `jobsRouter` | GET | `/mine/applications` | `backend/src/modules/jobs/jobs.routes.js:11` |

| `jobsRouter` | GET | `/manage/mine` | `backend/src/modules/jobs/jobs.routes.js:12` |

| `jobsRouter` | GET | `/manage/read-only` | `backend/src/modules/jobs/jobs.routes.js:13` |

| `jobsRouter` | GET | `/applications/manage` | `backend/src/modules/jobs/jobs.routes.js:14` |

| `jobsRouter` | GET | `/applications/monitor` | `backend/src/modules/jobs/jobs.routes.js:15` |

| `jobsRouter` | GET | `/applications/talent-pool` | `backend/src/modules/jobs/jobs.routes.js:16` |

| `jobsRouter` | POST | `/applications/:applicationId/accept-offer` | `backend/src/modules/jobs/jobs.routes.js:17` |

| `jobsRouter` | POST | `/applications/:applicationId/withdraw` | `backend/src/modules/jobs/jobs.routes.js:22` |

| `jobsRouter` | GET | `/` | `backend/src/modules/jobs/jobs.routes.js:24` |

| `jobsRouter` | GET | `/:jobId/recommendations` | `backend/src/modules/jobs/jobs.routes.js:25` |

| `jobsRouter` | GET | `/:jobId/recommendations/candidates` | `backend/src/modules/jobs/jobs.routes.js:26` |

| `jobsRouter` | POST | `/:jobId/recommendations` | `backend/src/modules/jobs/jobs.routes.js:30` |

| `jobsRouter` | POST | `/:jobId/recommendations/:recommendationId/accept` | `backend/src/modules/jobs/jobs.routes.js:35` |

| `jobsRouter` | GET | `/:jobId/applications` | `backend/src/modules/jobs/jobs.routes.js:39` |

| `jobsRouter` | PATCH | `/:jobId/applications/:applicationId/status` | `backend/src/modules/jobs/jobs.routes.js:40` |

| `jobsRouter` | GET | `/:jobId` | `backend/src/modules/jobs/jobs.routes.js:45` |

| `jobsRouter` | POST | `/:jobId/apply` | `backend/src/modules/jobs/jobs.routes.js:46` |

| `jobsRouter` | POST | `/` | `backend/src/modules/jobs/jobs.routes.js:52` |

| `jobsRouter` | PATCH | `/:jobId` | `backend/src/modules/jobs/jobs.routes.js:53` |

| `jobsRouter` | PATCH | `/:jobId/status` | `backend/src/modules/jobs/jobs.routes.js:54` |

| `jobsRouter` | DELETE | `/:jobId` | `backend/src/modules/jobs/jobs.routes.js:55` |

| `merchantsPublicRouter` | GET | `/` | `backend/src/modules/merchants/merchants.routes.js:11` |

| `merchantsPublicRouter` | GET | `/activities` | `backend/src/modules/merchants/merchants.routes.js:12` |

| `merchantsPublicRouter` | GET | `/discovery/options` | `backend/src/modules/merchants/merchants.routes.js:13` |

| `merchantsPublicRouter` | GET | `/:merchantId(\\d+)` | `backend/src/modules/merchants/merchants.routes.js:14` |

| `merchantsPublicRouter` | GET | `/:merchantId(\\d+)/products` | `backend/src/modules/merchants/merchants.routes.js:15` |

| `merchantsPublicRouter` | GET | `/:merchantId(\\d+)/categories` | `backend/src/modules/merchants/merchants.routes.js:16` |

| `merchantsRouter` | GET | `/discovery` | `backend/src/modules/merchants/merchants.routes.js:18` |

| `merchantsRouter` | GET | `/ad-board` | `backend/src/modules/merchants/merchants.routes.js:19` |

| `merchantsRouter` | POST | `/ad-board/:adId(\\d+)/impression` | `backend/src/modules/merchants/merchants.routes.js:20` |

| `merchantsRouter` | POST | `/ad-board/:adId(\\d+)/click` | `backend/src/modules/merchants/merchants.routes.js:26` |

| `merchantsRouter` | GET | `/nearby` | `backend/src/modules/merchants/merchants.routes.js:32` |

| `merchantsRouter` | POST | `/` | `backend/src/modules/merchants/merchants.routes.js:33` |

| `mimoRouter` | POST | `/chat` | `backend/src/modules/mimo/mimo.routes.js:23` |

| `mimoRouter` | POST | `/feedback` | `backend/src/modules/mimo/mimo.routes.js:30` |

| `mimoRouter` | POST | `/cart-added` | `backend/src/modules/mimo/mimo.routes.js:31` |

| `mimoRouter` | POST | `/local-turn` | `backend/src/modules/mimo/mimo.routes.js:32` |

| `mimoRouter` | GET | `/admin/insights` | `backend/src/modules/mimo/mimo.routes.js:33` |

| `mimoRouter` | POST | `/admin/tickets/:ticketId/teach` | `backend/src/modules/mimo/mimo.routes.js:34` |

| `mimoRouter` | GET | `/admin/dashboard` | `backend/src/modules/mimo/mimo.routes.js:40` |

| `mimoRouter` | GET | `/admin/providers` | `backend/src/modules/mimo/mimo.routes.js:41` |

| `mimoRouter` | GET | `/admin/knowledge` | `backend/src/modules/mimo/mimo.routes.js:42` |

| `mimoRouter` | PATCH | `/admin/knowledge/:id` | `backend/src/modules/mimo/mimo.routes.js:43` |

| `mimoRouter` | DELETE | `/admin/knowledge/:id` | `backend/src/modules/mimo/mimo.routes.js:44` |

| `mimoRouter` | GET | `/directory` | `backend/src/modules/mimo/mimo.routes.js:45` |

| `mimoRouter` | GET | `/nudge` | `backend/src/modules/mimo/mimo.routes.js:46` |

| `mimoRouter` | POST | `/proactive` | `backend/src/modules/mimo/mimo.routes.js:47` |

| `notificationsRouter` | GET | `/` | `backend/src/modules/notifications/notifications.routes.js:25` |

| `notificationsRouter` | GET | `/unread-count` | `backend/src/modules/notifications/notifications.routes.js:26` |

| `notificationsRouter` | GET | `/stream` | `backend/src/modules/notifications/notifications.routes.js:28` |

| `notificationsRouter` | GET | `/push-status` | `backend/src/modules/notifications/notifications.routes.js:29` |

| `notificationsRouter` | POST | `/push-token` | `backend/src/modules/notifications/notifications.routes.js:30` |

| `notificationsRouter` | POST | `/actions/track` | `backend/src/modules/notifications/notifications.routes.js:31` |

| `notificationsRouter` | DELETE | `/push-token` | `backend/src/modules/notifications/notifications.routes.js:32` |

| `notificationsRouter` | PATCH | `/:notificationId/read` | `backend/src/modules/notifications/notifications.routes.js:33` |

| `notificationsRouter` | PATCH | `/read-all` | `backend/src/modules/notifications/notifications.routes.js:34` |

| `ordersRouter` | GET | `/public/track/:token` | `backend/src/modules/orders/orders.routes.js:10` |

| `ordersRouter` | GET | `/public/track/:token/stream` | `backend/src/modules/orders/orders.routes.js:11` |

| `ordersRouter` | POST | `/preview` | `backend/src/modules/orders/orders.routes.js:15` |

| `ordersRouter` | POST | `/` | `backend/src/modules/orders/orders.routes.js:21` |

| `ordersRouter` | GET | `/my` | `backend/src/modules/orders/orders.routes.js:22` |

| `ordersRouter` | GET | `/action-reasons` | `backend/src/modules/orders/orders.routes.js:23` |

| `ordersRouter` | GET | `/groups/:groupId` | `backend/src/modules/orders/orders.routes.js:24` |

| `ordersRouter` | GET | `/favorites/ids` | `backend/src/modules/orders/orders.routes.js:25` |

| `ordersRouter` | GET | `/favorites` | `backend/src/modules/orders/orders.routes.js:26` |

| `ordersRouter` | POST | `/favorites/:productId` | `backend/src/modules/orders/orders.routes.js:27` |

| `ordersRouter` | DELETE | `/favorites/:productId` | `backend/src/modules/orders/orders.routes.js:28` |

| `ordersRouter` | POST | `/:orderId/cancel` | `backend/src/modules/orders/orders.routes.js:33` |

| `ordersRouter` | POST | `/:orderId/request-return` | `backend/src/modules/orders/orders.routes.js:34` |

| `ordersRouter` | POST | `/:orderId/reorder` | `backend/src/modules/orders/orders.routes.js:39` |

| `ordersRouter` | GET | `/:orderId/tracking` | `backend/src/modules/orders/orders.routes.js:45` |

| `ordersRouter` | POST | `/:orderId/share-token` | `backend/src/modules/orders/orders.routes.js:46` |

| `ordersRouter` | POST | `/:orderId/confirm-delivered` | `backend/src/modules/orders/orders.routes.js:47` |

| `ordersRouter` | GET | `/:orderId/revisions` | `backend/src/modules/orders/orders.routes.js:52` |

| `ordersRouter` | POST | `/:orderId/revisions/:revisionId/customer-approve` | `backend/src/modules/orders/orders.routes.js:57` |

| `ordersRouter` | POST | `/:orderId/revisions/:revisionId/reject` | `backend/src/modules/orders/orders.routes.js:62` |

| `ordersRouter` | POST | `/:orderId/rate-delivery` | `backend/src/modules/orders/orders.routes.js:67` |

| `ordersRouter` | POST | `/:orderId/rate-merchant` | `backend/src/modules/orders/orders.routes.js:68` |

| `ordersRouter` | GET | `/products/:productId/reviews` | `backend/src/modules/orders/orders.routes.js:70` |

| `ordersRouter` | POST | `/products/:productId/reviews` | `backend/src/modules/orders/orders.routes.js:75` |

| `ordersRouter` | DELETE | `/products/:productId/reviews` | `backend/src/modules/orders/orders.routes.js:80` |

| `ownerRouter` | POST | `/register` | `backend/src/modules/owner/owner.routes.js:12` |

| `ownerRouter` | GET | `/merchant` | `backend/src/modules/owner/owner.routes.js:23` |

| `ownerRouter` | POST | `/merchant/financial-terms/accept` | `backend/src/modules/owner/owner.routes.js:24` |

| `ownerRouter` | POST | `/merchant/financial-terms/reject` | `backend/src/modules/owner/owner.routes.js:25` |

| `ownerRouter` | PUT | `/merchant` | `backend/src/modules/owner/owner.routes.js:26` |

| `ownerRouter` | GET | `/categories` | `backend/src/modules/owner/owner.routes.js:36` |

| `ownerRouter` | POST | `/categories` | `backend/src/modules/owner/owner.routes.js:37` |

| `ownerRouter` | PUT | `/categories/:categoryId` | `backend/src/modules/owner/owner.routes.js:38` |

| `ownerRouter` | DELETE | `/categories/:categoryId` | `backend/src/modules/owner/owner.routes.js:39` |

| `ownerRouter` | GET | `/inventory/daily` | `backend/src/modules/owner/owner.routes.js:41` |

| `ownerRouter` | PATCH | `/inventory/products/:productId` | `backend/src/modules/owner/owner.routes.js:42` |

| `ownerRouter` | POST | `/inventory/daily-check` | `backend/src/modules/owner/owner.routes.js:43` |

| `ownerRouter` | GET | `/products` | `backend/src/modules/owner/owner.routes.js:45` |

| `ownerRouter` | GET | `/products/:productId` | `backend/src/modules/owner/owner.routes.js:46` |

| `ownerRouter` | GET | `/offers` | `backend/src/modules/owner/owner.routes.js:47` |

| `ownerRouter` | POST | `/products` | `backend/src/modules/owner/owner.routes.js:53` |

| `ownerRouter` | POST | `/offers` | `backend/src/modules/owner/owner.routes.js:54` |

| `ownerRouter` | PUT | `/products/:productId` | `backend/src/modules/owner/owner.routes.js:55` |

| `ownerRouter` | PATCH | `/products/:productId/availability` | `backend/src/modules/owner/owner.routes.js:60` |

| `ownerRouter` | PATCH | `/offers/:offerId` | `backend/src/modules/owner/owner.routes.js:61` |

| `ownerRouter` | DELETE | `/products/:productId` | `backend/src/modules/owner/owner.routes.js:62` |

| `ownerRouter` | DELETE | `/offers/:offerId` | `backend/src/modules/owner/owner.routes.js:63` |

| `ownerRouter` | GET | `/delivery-agents` | `backend/src/modules/owner/owner.routes.js:65` |

| `ownerRouter` | POST | `/delivery-agents` | `backend/src/modules/owner/owner.routes.js:66` |

| `ownerRouter` | POST | `/staff/delivery/assign-existing` | `backend/src/modules/owner/owner.routes.js:71` |

| `ownerRouter` | GET | `/staff/users/search` | `backend/src/modules/owner/owner.routes.js:72` |

| `ownerRouter` | GET | `/accountants` | `backend/src/modules/owner/owner.routes.js:73` |

| `ownerRouter` | POST | `/accountants` | `backend/src/modules/owner/owner.routes.js:74` |

| `ownerRouter` | POST | `/staff/accountants/assign-existing` | `backend/src/modules/owner/owner.routes.js:75` |

| `ownerRouter` | GET | `/hr-staff` | `backend/src/modules/owner/owner.routes.js:76` |

| `ownerRouter` | POST | `/hr-staff` | `backend/src/modules/owner/owner.routes.js:77` |

| `ownerRouter` | POST | `/staff/hr/assign-existing` | `backend/src/modules/owner/owner.routes.js:78` |

| `ownerRouter` | GET | `/orders/current` | `backend/src/modules/owner/owner.routes.js:79` |

| `ownerRouter` | GET | `/orders/history` | `backend/src/modules/owner/owner.routes.js:80` |

| `ownerRouter` | PATCH | `/orders/:orderId/status` | `backend/src/modules/owner/owner.routes.js:81` |

| `ownerRouter` | PATCH | `/orders/:orderId/assign-delivery` | `backend/src/modules/owner/owner.routes.js:82` |

| `ownerRouter` | PATCH | `/orders/:orderId/items/:productId/unavailable` | `backend/src/modules/owner/owner.routes.js:83` |

| `ownerRouter` | GET | `/orders/:orderId/revisions` | `backend/src/modules/owner/owner.routes.js:84` |

| `ownerRouter` | POST | `/orders/:orderId/revisions/:revisionId/merchant-approve` | `backend/src/modules/owner/owner.routes.js:88` |

| `ownerRouter` | POST | `/orders/:orderId/revisions/:revisionId/reject` | `backend/src/modules/owner/owner.routes.js:92` |

| `ownerRouter` | GET | `/analytics` | `backend/src/modules/owner/owner.routes.js:96` |

| `ownerRouter` | GET | `/orders/print-report` | `backend/src/modules/owner/owner.routes.js:97` |

| `ownerRouter` | GET | `/settlements/summary` | `backend/src/modules/owner/owner.routes.js:98` |

| `ownerRouter` | GET | `/subscription/summary` | `backend/src/modules/owner/owner.routes.js:99` |

| `ownerRouter` | POST | `/settlements/request` | `backend/src/modules/owner/owner.routes.js:100` |

| `paidUpgradesRouter` | GET | `/plans` | `backend/src/modules/paid-upgrades/paid-upgrades.routes.js:11` |

| `paidUpgradesRouter` | GET | `/me` | `backend/src/modules/paid-upgrades/paid-upgrades.routes.js:12` |

| `paidUpgradesRouter` | GET | `/requests` | `backend/src/modules/paid-upgrades/paid-upgrades.routes.js:13` |

| `paidUpgradesRouter` | POST | `/requests` | `backend/src/modules/paid-upgrades/paid-upgrades.routes.js:14` |

| `paidUpgradesRouter` | POST | `/requests/:requestId/cancel` | `backend/src/modules/paid-upgrades/paid-upgrades.routes.js:15` |

| `paidUpgradesAdminRouter` | GET | `/requests` | `backend/src/modules/paid-upgrades/paid-upgrades.routes.js:18` |

| `paidUpgradesAdminRouter` | PATCH | `/requests/:requestId/approve` | `backend/src/modules/paid-upgrades/paid-upgrades.routes.js:19` |

| `paidUpgradesAdminRouter` | PATCH | `/requests/:requestId/reject` | `backend/src/modules/paid-upgrades/paid-upgrades.routes.js:20` |

| `paidUpgradesAdminRouter` | PATCH | `/requests/:requestId/activate` | `backend/src/modules/paid-upgrades/paid-upgrades.routes.js:21` |

| `paymentsRouter` | POST | `/fib/callback/:publicId/:token` | `backend/src/modules/payments/payments.routes.js:16` |

| `paymentsRouter` | GET | `/card/return/:publicId` | `backend/src/modules/payments/payments.routes.js:18` |

| `paymentsRouter` | GET | `/methods` | `backend/src/modules/payments/payments.routes.js:20` |

| `paymentsRouter` | POST | `/checkout` | `backend/src/modules/payments/payments.routes.js:21` |

| `paymentsRouter` | GET | `/checkout/:publicId` | `backend/src/modules/payments/payments.routes.js:22` |

| `paymentsRouter` | POST | `/checkout/:publicId/cancel` | `backend/src/modules/payments/payments.routes.js:23` |

| `paymentsRouter` | GET | `/admin/checkouts` | `backend/src/modules/payments/payments.routes.js:25` |

| `paymentsRouter` | POST | `/admin/checkouts/:publicId/sync` | `backend/src/modules/payments/payments.routes.js:26` |

| `pharmacyRouter` | GET | `/attachments/:id/content` | `backend/src/modules/pharmacy/pharmacy.routes.js:11` |

| `pharmacyRouter` | POST | `/conversations` | `backend/src/modules/pharmacy/pharmacy.routes.js:15` |

| `pharmacyRouter` | GET | `/conversations` | `backend/src/modules/pharmacy/pharmacy.routes.js:16` |

| `pharmacyRouter` | GET | `/conversations/:id` | `backend/src/modules/pharmacy/pharmacy.routes.js:17` |

| `pharmacyRouter` | POST | `/conversations/:id/messages` | `backend/src/modules/pharmacy/pharmacy.routes.js:18` |

| `pharmacyRouter` | POST | `/conversations/:id/attachments` | `backend/src/modules/pharmacy/pharmacy.routes.js:19` |

| `pharmacyRouter` | POST | `/conversations/:id/proposed-carts` | `backend/src/modules/pharmacy/pharmacy.routes.js:24` |

| `pharmacyRouter` | POST | `/proposed-carts/:id/accept` | `backend/src/modules/pharmacy/pharmacy.routes.js:29` |

| `pharmacyRouter` | POST | `/proposed-carts/:id/reject` | `backend/src/modules/pharmacy/pharmacy.routes.js:30` |

| `pharmacyRouter` | POST | `/proposed-carts/:id/request-revision` | `backend/src/modules/pharmacy/pharmacy.routes.js:31` |

| `pharmacyRouter` | POST | `/proposed-carts/:id/convert-to-order` | `backend/src/modules/pharmacy/pharmacy.routes.js:36` |

| `pharmacyRouter` | GET | `/attachments/:id/access-url` | `backend/src/modules/pharmacy/pharmacy.routes.js:37` |

| `productsRouter` | GET | `/search` | `backend/src/modules/products/products.routes.js:12` |

| `productsRouter` | GET | `/:productId/summary` | `backend/src/modules/products/products.routes.js:19` |

| `productsRouter` | GET | `/:productId/details` | `backend/src/modules/products/products.routes.js:20` |

| `realEstateRouter` | GET | `/listings` | `backend/src/modules/real-estate/real-estate.routes.js:11` |

| `realEstateRouter` | GET | `/listings/:listingId` | `backend/src/modules/real-estate/real-estate.routes.js:12` |

| `realEstateRouter` | GET | `/listings/:listingId/similar` | `backend/src/modules/real-estate/real-estate.routes.js:13` |

| `realEstateRouter` | GET | `/saved` | `backend/src/modules/real-estate/real-estate.routes.js:15` |

| `realEstateRouter` | POST | `/listings/:listingId/save` | `backend/src/modules/real-estate/real-estate.routes.js:16` |

| `realEstateRouter` | DELETE | `/listings/:listingId/save` | `backend/src/modules/real-estate/real-estate.routes.js:17` |

| `realEstateRouter` | GET | `/workspace` | `backend/src/modules/real-estate/real-estate.routes.js:18` |

| `realEstateRouter` | POST | `/listings` | `backend/src/modules/real-estate/real-estate.routes.js:19` |

| `realEstateRouter` | PATCH | `/listings/:listingId` | `backend/src/modules/real-estate/real-estate.routes.js:24` |

| `realEstateRouter` | POST | `/listings/:listingId/mark-status` | `backend/src/modules/real-estate/real-estate.routes.js:29` |

| `realEstateAdminRouter` | GET | `/listings/pending` | `backend/src/modules/real-estate/real-estate.routes.js:32` |

| `realEstateAdminRouter` | PATCH | `/listings/:listingId/approve` | `backend/src/modules/real-estate/real-estate.routes.js:33` |

| `realEstateAdminRouter` | PATCH | `/listings/:listingId/reject` | `backend/src/modules/real-estate/real-estate.routes.js:34` |

| `realtimeRouter` | POST | `/token` | `backend/src/modules/realtime/realtime.routes.js:9` |

| `sectionAvailabilityPublicRouter` | GET | `/availability` | `backend/src/modules/sections/sections.routes.js:11` |

| `sectionAvailabilityAdminRouter` | GET | `/availability` | `backend/src/modules/sections/sections.routes.js:18` |

| `sectionAvailabilityAdminRouter` | GET | `/availability/audit` | `backend/src/modules/sections/sections.routes.js:19` |

| `sectionAvailabilityAdminRouter` | PATCH | `/availability/:sectionKey` | `backend/src/modules/sections/sections.routes.js:23` |

| `securityRouter` | POST | `/signing-material` | `backend/src/modules/security/security.routes.js:8` |

| `servicesPublicRouter` | GET | `/catalog` | `backend/src/modules/services/services.routes.js:17` |

| `servicesPublicRouter` | GET | `/categories` | `backend/src/modules/services/services.routes.js:18` |

| `servicesPublicRouter` | GET | `/search` | `backend/src/modules/services/services.routes.js:19` |

| `servicesPublicRouter` | GET | `/providers/:providerId` | `backend/src/modules/services/services.routes.js:20` |

| `servicesPublicRouter` | GET | `/offerings/:offeringId` | `backend/src/modules/services/services.routes.js:21` |

| `servicesPublicRouter` | GET | `/providers/:providerId/reviews` | `backend/src/modules/services/services.routes.js:22` |

| `servicesPublicRouter` | GET | `/offerings/:offeringId/reviews` | `backend/src/modules/services/services.routes.js:23` |

| `servicesPublicRouter` | POST | `/categories` | `backend/src/modules/services/services.routes.js:27` |

| `servicesPublicRouter` | POST | `/providers/:providerId/save` | `backend/src/modules/services/services.routes.js:28` |

| `servicesPublicRouter` | DELETE | `/providers/:providerId/save` | `backend/src/modules/services/services.routes.js:29` |

| `servicesPublicRouter` | POST | `/offerings/:offeringId/save` | `backend/src/modules/services/services.routes.js:30` |

| `servicesPublicRouter` | DELETE | `/offerings/:offeringId/save` | `backend/src/modules/services/services.routes.js:31` |

| `servicesPublicRouter` | GET | `/saved/providers` | `backend/src/modules/services/services.routes.js:32` |

| `servicesPublicRouter` | GET | `/saved/offerings` | `backend/src/modules/services/services.routes.js:33` |

| `servicesPublicRouter` | GET | `/recent-views` | `backend/src/modules/services/services.routes.js:34` |

| `servicesProviderRouter` | POST | `/register` | `backend/src/modules/services/services.routes.js:37` |

| `servicesProviderRouter` | POST | `/application/status` | `backend/src/modules/services/services.routes.js:46` |

| `servicesProviderRouter` | POST | `/subscription/status` | `backend/src/modules/services/services.routes.js:47` |

| `servicesProviderRouter` | POST | `/subscription/requests/:requestId/respond-offer` | `backend/src/modules/services/services.routes.js:48` |

| `servicesProviderRouter` | GET | `/workspace` | `backend/src/modules/services/services.routes.js:54` |

| `servicesProviderRouter` | GET | `/employees` | `backend/src/modules/services/services.routes.js:55` |

| `servicesProviderRouter` | POST | `/employees/invite` | `backend/src/modules/services/services.routes.js:56` |

| `servicesProviderRouter` | POST | `/employees/upsert` | `backend/src/modules/services/services.routes.js:57` |

| `servicesProviderRouter` | GET | `/employees/activity-log` | `backend/src/modules/services/services.routes.js:58` |

| `servicesProviderRouter` | GET | `/profile` | `backend/src/modules/services/services.routes.js:59` |

| `servicesProviderRouter` | PATCH | `/profile` | `backend/src/modules/services/services.routes.js:60` |

| `servicesProviderRouter` | POST | `/offerings` | `backend/src/modules/services/services.routes.js:68` |

| `servicesProviderRouter` | PATCH | `/offerings/:offeringId` | `backend/src/modules/services/services.routes.js:69` |

| `servicesProviderRouter` | PUT | `/offerings/:offeringId/pricing` | `backend/src/modules/services/services.routes.js:74` |

| `servicesProviderRouter` | POST | `/promotions` | `backend/src/modules/services/services.routes.js:75` |

| `servicesProviderRouter` | POST | `/portfolio` | `backend/src/modules/services/services.routes.js:76` |

| `servicesProviderRouter` | DELETE | `/portfolio/:portfolioId` | `backend/src/modules/services/services.routes.js:81` |

| `servicesProviderRouter` | POST | `/category-suggestions` | `backend/src/modules/services/services.routes.js:82` |

| `servicesProviderRouter` | GET | `/category-suggestions` | `backend/src/modules/services/services.routes.js:83` |

| `servicesProviderRouter` | GET | `/requests` | `backend/src/modules/services/services.routes.js:84` |

| `servicesProviderRouter` | POST | `/requests/:requestId/quotes` | `backend/src/modules/services/services.routes.js:85` |

| `servicesProviderRouter` | POST | `/requests/:requestId/status` | `backend/src/modules/services/services.routes.js:86` |

| `servicesProviderRouter` | POST | `/requests/:requestId/price-adjustment` | `backend/src/modules/services/services.routes.js:87` |

| `servicesProviderRouter` | POST | `/requests/:requestId/payment/confirm` | `backend/src/modules/services/services.routes.js:88` |

| `servicesProviderRouter` | GET | `/requests/:requestId/messages` | `backend/src/modules/services/services.routes.js:89` |

| `servicesProviderRouter` | POST | `/requests/:requestId/messages` | `backend/src/modules/services/services.routes.js:90` |

| `servicesProviderRouter` | POST | `/requests/:requestId/route` | `backend/src/modules/services/services.routes.js:91` |

| `servicesRequestsRouter` | POST | `/` | `backend/src/modules/services/services.routes.js:95` |

| `servicesRequestsRouter` | POST | `/central` | `backend/src/modules/services/services.routes.js:96` |

| `servicesRequestsRouter` | POST | `/preview` | `backend/src/modules/services/services.routes.js:101` |

| `servicesRequestsRouter` | GET | `/mine` | `backend/src/modules/services/services.routes.js:102` |

| `servicesRequestsRouter` | POST | `/:requestId/emergency-location` | `backend/src/modules/services/services.routes.js:103` |

| `servicesRequestsRouter` | GET | `/:requestId/emergency-thread` | `backend/src/modules/services/services.routes.js:104` |

| `servicesRequestsRouter` | POST | `/:requestId/emergency-thread/messages` | `backend/src/modules/services/services.routes.js:105` |

| `servicesRequestsRouter` | GET | `/:requestId` | `backend/src/modules/services/services.routes.js:106` |

| `servicesRequestsRouter` | POST | `/:requestId/status` | `backend/src/modules/services/services.routes.js:107` |

| `servicesRequestsRouter` | POST | `/:requestId/coupon` | `backend/src/modules/services/services.routes.js:108` |

| `servicesRequestsRouter` | POST | `/:requestId/payment/submit` | `backend/src/modules/services/services.routes.js:109` |

| `servicesRequestsRouter` | GET | `/:requestId/messages` | `backend/src/modules/services/services.routes.js:110` |

| `servicesRequestsRouter` | POST | `/:requestId/messages` | `backend/src/modules/services/services.routes.js:111` |

| `servicesRequestsRouter` | POST | `/:requestId/quotes/:quoteId/respond` | `backend/src/modules/services/services.routes.js:112` |

| `servicesReviewsRouter` | GET | `/provider/:providerId` | `backend/src/modules/services/services.routes.js:115` |

| `servicesReviewsRouter` | GET | `/offering/:offeringId` | `backend/src/modules/services/services.routes.js:116` |

| `servicesReviewsRouter` | POST | `/` | `backend/src/modules/services/services.routes.js:118` |

| `servicesAdminRouter` | GET | `/emergencies` | `backend/src/modules/services/services.routes.js:122` |

| `servicesAdminRouter` | GET | `/emergencies/:requestId` | `backend/src/modules/services/services.routes.js:123` |

| `servicesAdminRouter` | POST | `/emergencies/:requestId/messages` | `backend/src/modules/services/services.routes.js:124` |

| `servicesAdminRouter` | GET | `/subscription-requests` | `backend/src/modules/services/services.routes.js:129` |

| `servicesAdminRouter` | POST | `/subscription-requests/:requestId/offer` | `backend/src/modules/services/services.routes.js:130` |

| `servicesAdminRouter` | POST | `/subscription-requests/:requestId/reject` | `backend/src/modules/services/services.routes.js:134` |

| `servicesAdminRouter` | POST | `/subscription-requests/:requestId/confirm-cash-payment` | `backend/src/modules/services/services.routes.js:138` |

| `servicesAdminRouter` | GET | `/providers/pending` | `backend/src/modules/services/services.routes.js:142` |

| `servicesAdminRouter` | PATCH | `/providers/:providerId/status` | `backend/src/modules/services/services.routes.js:143` |

| `servicesAdminRouter` | GET | `/offerings/pending` | `backend/src/modules/services/services.routes.js:144` |

| `servicesAdminRouter` | GET | `/categories` | `backend/src/modules/services/services.routes.js:145` |

| `servicesAdminRouter` | PATCH | `/offerings/:offeringId` | `backend/src/modules/services/services.routes.js:146` |

| `servicesAdminRouter` | PATCH | `/offerings/:offeringId/status` | `backend/src/modules/services/services.routes.js:147` |

| `servicesAdminRouter` | GET | `/categories/suggestions` | `backend/src/modules/services/services.routes.js:148` |

| `servicesAdminRouter` | PATCH | `/categories/suggestions/:suggestionId/review` | `backend/src/modules/services/services.routes.js:149` |

| `servicesAdminRouter` | GET | `/reports` | `backend/src/modules/services/services.routes.js:153` |

| `servicesAdminRouter` | PATCH | `/reports/:reportId/review` | `backend/src/modules/services/services.routes.js:154` |

| `servicesAdminRouter` | GET | `/requests` | `backend/src/modules/services/services.routes.js:155` |

| `servicesAdminRouter` | GET | `/stats` | `backend/src/modules/services/services.routes.js:156` |

| `servicesAdminRouter` | GET | `/settings` | `backend/src/modules/services/services.routes.js:157` |

| `servicesAdminRouter` | PUT | `/settings` | `backend/src/modules/services/services.routes.js:158` |

| `settingsPublicRouter` | GET | `/public` | `backend/src/modules/settings/settings.routes.js:8` |

| `subscriptionsAdminRouter` | GET | `/invoices` | `backend/src/modules/subscriptions/subscriptions.routes.js:16` |

| `subscriptionsAdminRouter` | GET | `/invoices/:invoiceId` | `backend/src/modules/subscriptions/subscriptions.routes.js:17` |

| `subscriptionsAdminRouter` | POST | `/generate` | `backend/src/modules/subscriptions/subscriptions.routes.js:18` |

| `subscriptionsAdminRouter` | POST | `/invoices/:invoiceId/payments` | `backend/src/modules/subscriptions/subscriptions.routes.js:19` |

| `subscriptionsAdminRouter` | POST | `/invoices/:invoiceId/waive` | `backend/src/modules/subscriptions/subscriptions.routes.js:20` |

| `supportRouter` | POST | `/attachments` | `backend/src/modules/support/support.routes.js:13` |

| `supportRouter` | POST | `/tickets` | `backend/src/modules/support/support.routes.js:19` |

| `supportRouter` | GET | `/tickets/mine` | `backend/src/modules/support/support.routes.js:20` |

| `supportRouter` | GET | `/tickets/:ticketId` | `backend/src/modules/support/support.routes.js:21` |

| `supportRouter` | POST | `/tickets/:ticketId/messages` | `backend/src/modules/support/support.routes.js:22` |

| `supportRouter` | POST | `/tickets/:ticketId/reopen` | `backend/src/modules/support/support.routes.js:23` |

| `supportRouter` | POST | `/tickets/:ticketId/rate` | `backend/src/modules/support/support.routes.js:24` |

| `taxiRouter` | GET | `/public/track/:token` | `backend/src/modules/taxi/taxi.routes.js:12` |

| `taxiRouter` | GET | `/public/track/:token/stream` | `backend/src/modules/taxi/taxi.routes.js:13` |

| `taxiRouter` | GET | `/vehicle-catalog` | `backend/src/modules/taxi/taxi.routes.js:14` |

| `taxiRouter` | POST | `/vehicle-catalog/makes` | `backend/src/modules/taxi/taxi.routes.js:15` |

| `taxiRouter` | POST | `/vehicle-catalog/models` | `backend/src/modules/taxi/taxi.routes.js:16` |

| `taxiRouter` | POST | `/captain/register` | `backend/src/modules/taxi/taxi.routes.js:17` |

| `taxiRouter` | GET | `/stream` | `backend/src/modules/taxi/taxi.routes.js:28` |

| `taxiRouter` | GET | `/rides/current` | `backend/src/modules/taxi/taxi.routes.js:30` |

| `taxiRouter` | GET | `/rides/history/me` | `backend/src/modules/taxi/taxi.routes.js:31` |

| `taxiRouter` | POST | `/rides` | `backend/src/modules/taxi/taxi.routes.js:32` |

| `taxiRouter` | POST | `/rides/:rideId/rebook` | `backend/src/modules/taxi/taxi.routes.js:33` |

| `taxiRouter` | POST | `/rides/:rideId/raise-fare` | `backend/src/modules/taxi/taxi.routes.js:34` |

| `taxiRouter` | GET | `/captains/nearby` | `backend/src/modules/taxi/taxi.routes.js:35` |

| `taxiRouter` | GET | `/rides/:rideId` | `backend/src/modules/taxi/taxi.routes.js:36` |

| `taxiRouter` | POST | `/rides/:rideId/cancel` | `backend/src/modules/taxi/taxi.routes.js:37` |

| `taxiRouter` | POST | `/rides/:rideId/emergency` | `backend/src/modules/taxi/taxi.routes.js:39` |

| `taxiRouter` | POST | `/rides/:rideId/rate` | `backend/src/modules/taxi/taxi.routes.js:40` |

| `taxiRouter` | POST | `/rides/:rideId/bids/current/reject` | `backend/src/modules/taxi/taxi.routes.js:41` |

| `taxiRouter` | POST | `/rides/:rideId/bids/current/counter` | `backend/src/modules/taxi/taxi.routes.js:46` |

| `taxiRouter` | POST | `/rides/:rideId/bids/:bidId/accept` | `backend/src/modules/taxi/taxi.routes.js:51` |

| `taxiRouter` | POST | `/rides/:rideId/bids/:bidId/reject` | `backend/src/modules/taxi/taxi.routes.js:56` |

| `taxiRouter` | POST | `/rides/:rideId/bids/:bidId/counter` | `backend/src/modules/taxi/taxi.routes.js:61` |

| `taxiRouter` | POST | `/rides/:rideId/share-token` | `backend/src/modules/taxi/taxi.routes.js:66` |

| `taxiRouter` | GET | `/rides/:rideId/share/friends` | `backend/src/modules/taxi/taxi.routes.js:67` |

| `taxiRouter` | POST | `/rides/:rideId/share/friends` | `backend/src/modules/taxi/taxi.routes.js:72` |

| `taxiRouter` | GET | `/rides/:rideId/shared-track` | `backend/src/modules/taxi/taxi.routes.js:77` |

| `taxiRouter` | GET | `/rides/:rideId/chat` | `backend/src/modules/taxi/taxi.routes.js:78` |

| `taxiRouter` | POST | `/rides/:rideId/chat` | `backend/src/modules/taxi/taxi.routes.js:79` |

| `taxiRouter` | GET | `/rides/:rideId/call` | `backend/src/modules/taxi/taxi.routes.js:80` |

| `taxiRouter` | POST | `/rides/:rideId/call/start` | `backend/src/modules/taxi/taxi.routes.js:81` |

| `taxiRouter` | POST | `/rides/:rideId/call/signal` | `backend/src/modules/taxi/taxi.routes.js:82` |

| `taxiRouter` | POST | `/rides/:rideId/call/end` | `backend/src/modules/taxi/taxi.routes.js:83` |

| `taxiRouter` | GET | `/saved-places` | `backend/src/modules/taxi/taxi.routes.js:84` |

| `taxiRouter` | POST | `/saved-places` | `backend/src/modules/taxi/taxi.routes.js:85` |

| `taxiRouter` | PATCH | `/saved-places/:id` | `backend/src/modules/taxi/taxi.routes.js:86` |

| `taxiRouter` | DELETE | `/saved-places/:id` | `backend/src/modules/taxi/taxi.routes.js:91` |

| `taxiRouter` | POST | `/saved-places/import-default-addresses` | `backend/src/modules/taxi/taxi.routes.js:96` |

| `taxiRouter` | GET | `/favorite-trips` | `backend/src/modules/taxi/taxi.routes.js:101` |

| `taxiRouter` | POST | `/favorite-trips` | `backend/src/modules/taxi/taxi.routes.js:102` |

| `taxiRouter` | PATCH | `/favorite-trips/:id` | `backend/src/modules/taxi/taxi.routes.js:103` |

| `taxiRouter` | DELETE | `/favorite-trips/:id` | `backend/src/modules/taxi/taxi.routes.js:108` |

| `taxiRouter` | GET | `/scheduled-rides` | `backend/src/modules/taxi/taxi.routes.js:113` |

| `taxiRouter` | POST | `/scheduled-rides` | `backend/src/modules/taxi/taxi.routes.js:114` |

| `taxiRouter` | POST | `/scheduled-rides/:id/cancel` | `backend/src/modules/taxi/taxi.routes.js:119` |

| `taxiRouter` | GET | `/coupons/mine` | `backend/src/modules/taxi/taxi.routes.js:124` |

| `taxiRouter` | POST | `/coupons/preview` | `backend/src/modules/taxi/taxi.routes.js:125` |

| `taxiRouter` | GET | `/rides/:rideId/complaint-eligibility` | `backend/src/modules/taxi/taxi.routes.js:126` |

| `taxiRouter` | GET | `/complaints` | `backend/src/modules/taxi/taxi.routes.js:131` |

| `taxiRouter` | POST | `/complaints` | `backend/src/modules/taxi/taxi.routes.js:132` |

| `taxiRouter` | POST | `/captain/presence` | `backend/src/modules/taxi/taxi.routes.js:134` |

| `taxiRouter` | GET | `/captain/nearby-requests` | `backend/src/modules/taxi/taxi.routes.js:135` |

| `taxiRouter` | GET | `/captain/current-ride` | `backend/src/modules/taxi/taxi.routes.js:140` |

| `taxiRouter` | GET | `/captain/history` | `backend/src/modules/taxi/taxi.routes.js:145` |

| `taxiRouter` | GET | `/captain/dashboard` | `backend/src/modules/taxi/taxi.routes.js:146` |

| `taxiRouter` | GET | `/captain/profile` | `backend/src/modules/taxi/taxi.routes.js:147` |

| `taxiRouter` | GET | `/captain/subscription` | `backend/src/modules/taxi/taxi.routes.js:148` |

| `taxiRouter` | POST | `/captain/subscription/request-cash-payment` | `backend/src/modules/taxi/taxi.routes.js:153` |

| `taxiRouter` | POST | `/captain/profile-edit-requests` | `backend/src/modules/taxi/taxi.routes.js:158` |

| `taxiRouter` | POST | `/rides/:rideId/bids` | `backend/src/modules/taxi/taxi.routes.js:164` |

| `taxiRouter` | POST | `/rides/:rideId/captain/accept-customer-fare` | `backend/src/modules/taxi/taxi.routes.js:165` |

| `taxiRouter` | POST | `/rides/:rideId/decline` | `backend/src/modules/taxi/taxi.routes.js:170` |

| `taxiRouter` | POST | `/rides/:rideId/captain/cancel` | `backend/src/modules/taxi/taxi.routes.js:171` |

| `taxiRouter` | POST | `/rides/:rideId/arrive` | `backend/src/modules/taxi/taxi.routes.js:172` |

| `taxiRouter` | POST | `/rides/:rideId/start` | `backend/src/modules/taxi/taxi.routes.js:173` |

| `taxiRouter` | POST | `/rides/:rideId/complete` | `backend/src/modules/taxi/taxi.routes.js:174` |

| `taxiRouter` | POST | `/rides/:rideId/location` | `backend/src/modules/taxi/taxi.routes.js:175` |

| `taxiRouter` | POST | `/rides/:rideId/rider-rating` | `backend/src/modules/taxi/taxi.routes.js:176` |

| `taxiRouter` | GET | `/captain/subscription/ledger` | `backend/src/modules/taxi/taxi.routes.js:181` |

| `taxiRouter` | GET | `/captain/contests` | `backend/src/modules/taxi/taxi.routes.js:186` |

| `taxiRouter` | GET | `/captain/rewards` | `backend/src/modules/taxi/taxi.routes.js:187` |

| `taxiRouter` | GET | `/captain/status` | `backend/src/modules/taxi/taxi.routes.js:188` |

| `usersRouter` | GET | `/me` | `backend/src/modules/users/users.routes.js:13` |

| `usersRouter` | PATCH | `/me` | `backend/src/modules/users/users.routes.js:14` |

| `usersRouter` | DELETE | `/me` | `backend/src/modules/users/users.routes.js:15` |

| `accountRouter` | DELETE | `/` | `backend/src/modules/users/users.routes.js:16` |

| `usersRouter` | GET | `/me/sessions` | `backend/src/modules/users/users.routes.js:19` |

| `usersRouter` | DELETE | `/me/sessions/:sessionId` | `backend/src/modules/users/users.routes.js:20` |

| `router` | POST | `/incidents/analyze` | `backend/src/ops/routes/ops.routes.js:303` |

| `router` | GET | `/incidents` | `backend/src/ops/routes/ops.routes.js:438` |

| `router` | GET | `/incidents/:id` | `backend/src/ops/routes/ops.routes.js:464` |

| `router` | POST | `/incidents/:id/approve-action` | `backend/src/ops/routes/ops.routes.js:481` |

| `router` | POST | `/incidents/:id/reject-action` | `backend/src/ops/routes/ops.routes.js:576` |

| `router` | POST | `/incidents/:id/create-github-issue` | `backend/src/ops/routes/ops.routes.js:611` |

| `router` | POST | `/incidents/:id/request-code-fix` | `backend/src/ops/routes/ops.routes.js:680` |

| `router` | POST | `/incidents/:id/mark-resolved` | `backend/src/ops/routes/ops.routes.js:791` |

| `router` | GET | `/actions/pending` | `backend/src/ops/routes/ops.routes.js:830` |

| `router` | GET | `/audit-logs` | `backend/src/ops/routes/ops.routes.js:846` |

| `router` | GET | `/status` | `backend/src/ops/routes/ops.routes.js:862` |

| `router` | GET | `/settings` | `backend/src/ops/routes/ops.routes.js:878` |

| `router` | PUT | `/settings` | `backend/src/ops/routes/ops.routes.js:892` |

| `router` | POST | `/sentry` | `backend/src/ops/routes/opsWebhooks.routes.js:140` |

| `router` | POST | `/datadog` | `backend/src/ops/routes/opsWebhooks.routes.js:155` |

| `router` | POST | `/github-actions` | `backend/src/ops/routes/opsWebhooks.routes.js:170` |

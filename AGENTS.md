# BestOffer Execution Notes

## Run
- Backend dev: `cd backend && npm install && npm run dev`
- Backend app server: `cd backend && npm run start:app`
- Backend ops server: `cd backend && npm run start:ops`
- Flutter app: `flutter pub get && flutter run`

## Tests
- Flutter: `flutter test`
- Backend unit/contracts: `cd backend && npm test`
- Backend checks: `cd backend && npm run permissions:check && npm run flow:check`
- Backend release verify (local fast): `cd backend && npm run verify:release:local`
- Backend release verify (Railway runtime, targets production): `cd backend && railway run --service bestoffer npm run verify:release:runtime:prod`
- Backend runtime security audit (targets production): `cd backend && railway run --service bestoffer npm run security:runtime:check:prod`
- Production safety: QA/E2E/load scripts default to a local server (`http://127.0.0.1:$PORT`, port 3000) and refuse production hosts (`*.railway.app`) and production-like databases unless the run opts in with `--allow-production` or `ALLOW_E2E_PRODUCTION_TARGET=true`. Being inside `railway run` is not an opt-in. Only the `:prod` scripts above (and `scripts/load/run-railway-load.ps1`) opt in.
- Backend E2E (local by default; start `npm run dev` first, or set `E2E_BASE_URL`):
  - Orders: `cd backend && npm run e2e:order:check`
  - Taxi: `cd backend && npm run e2e:taxi:check`
  - Community: `cd backend && npm run e2e:community:check`
  - Jobs: `cd backend && npm run e2e:jobs:check`
  - Pharmacy: `cd backend && npm run e2e:pharmacy:check`
- FIB online payment (stage, local QA DB only): `cd backend && node --env-file=.env.test src/scripts/fibStageCheck.js`

## Railway
- Current linked service: `railway status`
- Deploy backend (manual; git push does NOT deploy): `cd backend && npm run deploy:railway`
  - Writes `backend/src/build-info.json` (gitignored) with the root repo's HEAD SHA, branch, dirty flag and time, runs `railway up --ci --service bestoffer` from the repo root (`.railwayignore` uploads only `backend/`), then deletes the stamp.
  - Commit before deploying: a `gitDirty: true` stamp means the deployed code is not exactly that SHA.
  - Verify: `https://bestoffer-production.up.railway.app/version` → `gitCommitSha` should equal `git rev-parse HEAD` and `gitCommitSource` should be `build-info`. A bare `railway up` without the stamp falls back to the `GIT_COMMIT_SHA` / `RAILWAY_GIT_COMMIT_SHA` vars (`gitCommitSource` shows which).
- Run backend command on linked service: `cd backend && railway run <command>`
- Health smoke:
  - `https://bestoffer-production.up.railway.app/health`
  - `https://bestoffer-production.up.railway.app/ready`

## Load Tests
- Seed temporary Railway fixtures:
  - `cd backend && railway run node src/scripts/seedLoadFixtures.js --base-url https://bestoffer-production.up.railway.app --allow-production --customer-pool 50`
- Cleanup temporary Railway fixtures:
  - `cd backend && railway run node src/scripts/cleanupLoadFixtures.js --base-url https://bestoffer-production.up.railway.app --allow-production --run-tag <tag>`
- Mixed HTTP load with k6:
  - `k6 run tests/load/k6/mixed-workload.js -e BASE_URL=https://bestoffer-production.up.railway.app -e AUTH_TOKENS_FILE=<path-to-json> -e MERCHANT_ID=<id> -e PRODUCT_ID=<id> -e PHARMACY_MERCHANT_ID=<id> -e PHARMACY_PRODUCT_ID=<id> -e RUN_TAG=<tag>`
- SSE/realtime load:
  - `cd backend && $env:STRESS_AUTH_TOKENS_FILE='<path-to-json>'; node src/scripts/sseStreamStress.js --base-url https://bestoffer-production.up.railway.app --allow-production --users 250 --run-tag <tag>`
- Stage runner:
  - `powershell -File scripts/load/run-railway-load.ps1 -BaseUrl https://bestoffer-production.up.railway.app -Stages 25,50,100,250,500,1000,2500,5000`

## Done Criteria
- `flutter test` green
- `cd backend && npm test` green
- critical backend checks green
- Railway seed/load/cleanup commands complete without orphaned temp data
- final smoke on `/health` and `/ready` returns `200`

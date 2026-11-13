import fs from 'node:fs';
import path from 'node:path';

const output = path.resolve(process.argv[2] || 'railway-web-backup/public');
const removable = [
  'canvaskit/chromium',
  'canvaskit/webparagraph',
  'canvaskit/skwasm.js',
  'canvaskit/skwasm.wasm',
  'canvaskit/skwasm.js.symbols',
  'canvaskit/skwasm_heavy.js',
  'canvaskit/skwasm_heavy.wasm',
  'canvaskit/skwasm_heavy.js.symbols',
  'canvaskit/wimp.js',
  'canvaskit/wimp.wasm',
  'canvaskit/wimp.js.symbols',
  'canvaskit/canvaskit.js.symbols',
  'canvaskit/chromium/canvaskit.js.symbols'
];

for (const relative of removable) {
  fs.rmSync(path.join(output, relative), { recursive: true, force: true });
}

const bootstrapPath = path.join(output, 'flutter_bootstrap.js');
let bootstrap = fs.readFileSync(bootstrapPath, 'utf8');
if (!bootstrap.includes("canvasKitVariant: 'full'")) {
  bootstrap = bootstrap.replace(
    /_flutter\.loader\.load\(\{\s*entrypointUrl:/,
    "_flutter.loader.load({\n    config: { canvasKitVariant: 'full' },\n    entrypointUrl:"
  );
  if (!bootstrap.includes("canvasKitVariant: 'full'")) {
    throw new Error('Unable to force the full CanvasKit variant');
  }
  fs.writeFileSync(bootstrapPath, bootstrap);
}

const workerPath = path.join(output, 'flutter_service_worker.js');
const worker = fs.readFileSync(workerPath, 'utf8');
const match = worker.match(/const RESOURCES = (\{.*?\});\s*const CORE/s);
if (!match) {
  console.log('[railway-web] pruned bundle; service worker has no pre-cache manifest');
  process.exit(0);
}

const resources = JSON.parse(match[1]);
for (const key of Object.keys(resources)) {
  if (removable.some((relative) => key === relative || key.startsWith(`${relative}/`))) {
    delete resources[key];
  }
}

const updated = worker.replace(match[1], JSON.stringify(resources));
fs.writeFileSync(workerPath, updated);
console.log(`[railway-web] pruned bundle; ${Object.keys(resources).length} cached resources remain`);

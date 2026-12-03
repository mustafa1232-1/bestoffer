// Inlines the chathab 3D table into one page: node tool/chathab/build.mjs
// Engine: tool/chathab/gl.js + people.js (adapted copies of the domino ones)
// and tool/domino/hand.js unchanged. Geometry is baked here, like domino.
import fs from "node:fs";
import vm from "node:vm";
const src = (f) => new URL(f, import.meta.url);
const read = (f) => fs.readFileSync(src(f), "utf8");
const box = vm.createContext({ window: {}, console });
vm.runInContext(read("gl.js"), box);
vm.runInContext(read("../domino/hand.js"), box);
const hand = Buffer.from(vm.runInContext("window.DominoHand.pack(window.DominoHand.build())", box)).toString("base64");
vm.runInContext(read("people.js"), box);
const people = JSON.stringify(Object.fromEntries(Object.entries(vm.runInContext("window.DominoPeople.packAll()", box)).map(([k, v]) => [k, Buffer.from(v).toString("base64")])));
// The four card portraits ride inside the page as data URLs (about 60 KB), so
// the card faces work on file:// in the app WebView without the asset bridge.
const art = Object.fromEntries(["ace", "king", "queen", "joker"].map((k) => [k, "data:image/webp;base64," + fs.readFileSync(new URL(`../../assets/games/chathab/p_${k}.webp`, import.meta.url)).toString("base64")]));
const page = read("index.src.html").replace(
  /<script src="([./a-z-]+[.]js)"><[/]script>/g,
  (_, f) => `<script>
${f.endsWith("hand.js") ? `window.DominoHandGeo="${hand}";
` : f === "people.js" ? `window.DominoPeopleGeo=${people};
` : f === "scene.js" ? `window.ChathabCardArt=${JSON.stringify(art)};
` : ""}${read(f)}</script>
`
);
const out = new URL("../../assets/games/chathab/scene3d/index.html", import.meta.url);
fs.mkdirSync(new URL("./", out), { recursive: true });
fs.writeFileSync(out, page);
console.log("chathab scene3d:", (page.length / 1024).toFixed(0), "KB");

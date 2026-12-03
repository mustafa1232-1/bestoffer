// Inlines the domino scene into one page: node tool/domino/build.mjs
// One file on purpose: hosting caches *.js for a year, this page is revalidated.
import fs from "node:fs";
import vm from "node:vm";
const read = (f) => fs.readFileSync(new URL(f, import.meta.url), "utf8");
const box = vm.createContext({ window: {}, console });
vm.runInContext(read("gl.js"), box);
vm.runInContext(read("hand.js"), box);
const hand = Buffer.from(vm.runInContext("window.DominoHand.pack(window.DominoHand.build())", box)).toString("base64");
vm.runInContext(read("people.js"), box);
const people = JSON.stringify(Object.fromEntries(Object.entries(vm.runInContext("window.DominoPeople.packAll()", box)).map(([k, v]) => [k, Buffer.from(v).toString("base64")])));
const page = read("index.src.html").replace(
  /<script src="([a-z]+[.]js)"><[/]script>/g,
  (_, f) => `<script>
${f === "hand.js" ? `window.DominoHandGeo="${hand}";
` : f === "people.js" ? `window.DominoPeopleGeo=${people};
` : ""}${read(f)}</script>
`
);
const out = new URL("../../assets/games/domino/index.html", import.meta.url);
fs.mkdirSync(new URL("./", out), { recursive: true });
fs.writeFileSync(out, page);

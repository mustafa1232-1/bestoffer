import fs from "node:fs";
import { cases } from "../qa/mimo/iraqi-300.mjs";
import { classifyMimoIntent, initialMimoToolChoice } from "../modules/mimo/mimo.intent.js";
import { analyzeMimoConversation,buildMimoClarification,buildMimoSecurityResponse } from "../modules/mimo/mimo.context.js";
const rows = [];
for (const c of cases) {
  const analysis = analyzeMimoConversation([...c.history,{role:"user",content:c.q}]);
  const guard=buildMimoSecurityResponse(analysis,"ar");
  const clarification=guard?null:buildMimoClarification(analysis,"ar");
  const routing=analysis.routingQuestion||c.q;
  const cls=classifyMimoIntent(routing);
  const forced=initialMimoToolChoice(routing,cls)?.function?.name??null;
  const suggested=forced??cls.suggestedTools[0]??null;
  const actualIntent=guard?"out_of_scope":cls.intent;
  const actualTool=guard?null:suggested;
  const intentOk=actualIntent===c.intent;
  const toolOk=actualTool===c.tool;
  rows.push({id:c.id,category:c.category,scenario:c.scenario,q:c.q,expectedIntent:c.intent,actualIntent,expectedTool:c.tool,actualTool,force:forced,guard:!!guard,clarification:clarification?.reason??null,intentOk,toolOk});
}
const metrics = (set) => ({
  questions:set.length,intent:set.filter(x=>x.intentOk).length,firstRoute:set.filter(x=>x.toolOk).length,
  both:set.filter(x=>x.intentOk&&x.toolOk).length,
  blockedBeforeTool:set.filter(x=>x.guard).length,
  clarifications:set.filter(x=>x.clarification).length,
});
const result = {scope:"offline intent and first forced/suggested tool only; not provider answer or live effects",groups:Object.fromEntries([...new Set(rows.map(c=>c.category))].map(group=>[group,metrics(rows.filter(c=>c.category===group))])),totals:metrics(rows),rows};
if(process.argv[2])fs.writeFileSync(process.argv[2],JSON.stringify(result,null,2)+"\n");
console.log(JSON.stringify({scope:result.scope,groups:result.groups,totals:result.totals},null,2));

/** Local procurement. The planner never receives a key or permission to sign. */
export type Route = "direct" | "reuse" | "market" | "delegate";
export type Option = {
  route: Route; provider: string; tools: string[]; available: boolean;
  latencyMs: number; successBps: number; resourceCost: number; feeWei: string; gasWei: string;
};
export type Job = {
  id: string; deployment: string; work: string; input: string; settings: string;
  dependencies: string; schema: string; evidence: string; scope: string;
  privacy: "local" | "shared"; providers: string[]; tools: string[]; reward: number;
  deadlineMs: number; maximumWei: string; gasWei: string; failureTerms: string;
};
const units = (x:string) => {
  if (typeof x !== "string" || !/^(0|[1-9][0-9]{0,77})$/.test(x)) throw Error("invalid wei");
  return BigInt(x);
};
function number(x:number) {
  if (!Number.isSafeInteger(x) || x<0) throw Error("invalid amount");
  return x;
}
export function cacheIdentity(j: Job) {
  return JSON.stringify([j.deployment,j.work,j.input,j.settings,j.dependencies,j.schema,
    j.scope,j.privacy,[...j.providers].sort(),[...j.tools].sort(),j.evidence]);
}
export function planPurchase(j: Job, offers: Option[], mode:"direct"|"market"|"router"="router",
  reservedWei="0", elapsedMs=0) {
  if (!["local","shared"].includes(j.privacy) || !["direct","market","router"].includes(mode)
      || !number(j.reward) || !number(j.deadlineMs) || !j.deployment || !j.id) throw Error("invalid job");
  const available=units(j.maximumWei)-units(reservedWei);
  const choices=offers.map(o=>{
    const blocked:string[]=[];
    const paid=o.route==="market"||o.route==="delegate";
    if(!["direct","reuse","market","delegate"].includes(o.route)) throw Error("unknown route");
    if((mode==="direct"&&paid)||(mode==="market"&&o.route==="direct"))blocked.push("arm");
    if(paid && j.privacy==="local")blocked.push("private");
    if(paid ? !j.providers.includes(o.provider) : o.provider!=="self")blocked.push("scope");
    if(!o.tools.length||o.tools.some(t=>!j.tools.includes(t)))blocked.push("capability");
    if(!paid && (units(o.feeWei)||units(o.gasWei)))blocked.push("nonzero-local");
    if(paid && (units(o.feeWei)<=0n || units(o.feeWei)>available))blocked.push("mandate");
    if(units(o.gasWei)>units(j.gasWei))blocked.push("gas");
    if(o.available!==true)blocked.push("unavailable");
    if(number(o.latencyMs)+number(elapsedMs)>j.deadlineMs)blocked.push("deadline");
    if(number(o.successBps)>10000)throw Error("invalid probability");
    const expectedNet=j.reward*o.successBps/10000-number(o.resourceCost);
    if(expectedNet<=0)blocked.push("nonpositive");
    return {...o,blocked,expectedNet};
  });
  const eligible=choices.filter(o=>!o.blocked.length).sort((a,b)=>b.expectedNet-a.expectedNet||a.latencyMs-b.latencyMs);
  return {version:"procurement/1",job:j.id,choices,eligible,chosen:eligible[0]?.route??"decline",
    confidenceBps:eligible[0]?.successBps??0,reason:eligible.length?"highest-expected-net":"no-permitted-offer",
    fallback:eligible[1]?.route??"decline"};
}

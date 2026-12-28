import { isAddress, recoverMessageAddress, type Hex } from "viem";
import { computeIdentity } from "./exchange.ts";

/** Base units are decimal strings. All timestamps are UNIX seconds. */
export type ServiceMandate = {
  chainId: number; genesis: string; contract: string; buyer: string; mandate: string; workflow: string;
  providers: string[]; suppliers: string[]; principalCap: string; grossCap: string; feeCap: string;
  shared: boolean; revision: number; deadline: number;
};
export type ServiceQuote = {
  id: string; stage: string; provider: string; supplier: string; reserve: string; price: string; share: string;
  expiry: number; lease: string; outputSpec: string; revision: number; validUntil: number;
  slot: string; observed: number;
};
export type ServiceOffer = { quote: ServiceQuote; signature: string };
type Brief = { id:string; token:string; brief:Record<string, unknown>; mandate:Record<string, unknown> };

/** Construct the local request after explicit consent. Sends no transaction. */
export function prepareServiceOrder(input: Brief, mode: "buy" | "local") {
  const { id, token, brief, mandate }=input;
  if (!(mode==="buy" || mode==="local") ||
      ![id,token].every(x=>typeof x==="string" && x.length>0) ||
      ![brief,mandate].every(x=>x && typeof x==="object" && !Array.isArray(x))) throw Error("Invalid brief");
  return { token,id,brief,mandate,mode,consent:true };
}

const word = (s:string) => typeof s==="string" && /^0x[0-9a-fA-F]{64}$/.test(s) && BigInt(s)!==0n;
const addr = (s:string) => typeof s==="string" && isAddress(s,{ strict:false }) && BigInt(s)!==0n;
const uint = (s:string) => typeof s==="string" && /^(0|[1-9][0-9]{0,77})$/.test(s) && BigInt(s)<2n**256n;
const quoteFields = "expiry,id,lease,observed,outputSpec,price,provider,reserve,revision,share,slot,stage,supplier,validUntil";
const positive = (n:number) => Number.isSafeInteger(n) && n>0;

export function serviceOfferHash(policy: ServiceMandate, quote: ServiceQuote) {
  return computeIdentity({version:"service/1",policy,quote});
}

/** Read-only quote checks. This does not contact a provider or reserve a slot. */
export async function previewService(policy: ServiceMandate, offers: ServiceOffer[], now: number) {
  if (![now,policy.chainId,policy.revision,policy.deadline].every(positive) ||
      ![policy.genesis,policy.workflow,policy.mandate].every(word) ||
      ![policy.principalCap,policy.grossCap,policy.feeCap].every(uint) ||
      ![policy.contract,policy.buyer,...policy.providers,...policy.suppliers].every(addr) ||
      BigInt(policy.principalCap)===0n || BigInt(policy.grossCap)===0n || BigInt(policy.feeCap)===0n ||
      policy.buyer.toLowerCase()===policy.contract.toLowerCase() || offers.length>32) throw Error("Invalid policy");
  const results = await Promise.all(offers.map(async ({quote:q,signature})=>{
    const rejected:string[]=[];
    const signer=await recoverMessageAddress({
      message:{raw:serviceOfferHash(policy,q)}, signature:signature as Hex,
    }).catch(()=>null);
    if (!signer || signer.toLowerCase()!==q.provider.toLowerCase()) rejected.push("signature");
    if (Object.keys(q).sort().join(",")!==quoteFields || ![q.id,q.stage,q.lease,q.outputSpec].every(word) || q.revision!==policy.revision ||
        typeof q.slot!=="string" || !q.slot || q.slot.length>256) rejected.push("terms");
    if (offers.filter(r=>r.quote.id===q.id).length!==1) rejected.push("duplicate");
    if (![q.provider,q.supplier].every(addr) || policy.shared!==true ||
        !policy.providers.some(a=>a.toLowerCase()===q.provider.toLowerCase()) ||
        !policy.suppliers.some(a=>a.toLowerCase()===q.supplier.toLowerCase()) ||
        [policy.contract,policy.buyer].some(a=>[q.provider,q.supplier].some(b=>a.toLowerCase()===b.toLowerCase()))) rejected.push("scope");
    if (![q.observed,q.validUntil,q.expiry].every(positive) || q.observed>now ||
        now>=q.validUntil || q.validUntil>q.expiry || q.expiry>policy.deadline) rejected.push("window");
    if (![q.reserve,q.price,q.share].every(uint) || BigInt(q.price)<=BigInt(q.share) ||
        BigInt(q.price)>BigInt(q.reserve) || BigInt(q.reserve)>BigInt(policy.principalCap) ||
        BigInt(q.price)>BigInt(policy.grossCap)) rejected.push("limit");
    return { id:q.id, stage:q.stage, price:q.price, rejected };
  }));
  const eligible=results.filter(r=>!r.rejected.length).sort((a,b)=>{
    const d=BigInt(a.price)-BigInt(b.price);
    return d===0n ? a.id.localeCompare(b.id) : d<0n ? -1 : 1;
  });
  return {version:"service/1",eligible,results};
}

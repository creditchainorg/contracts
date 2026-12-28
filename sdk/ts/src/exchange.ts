import { keccak256, stringToBytes, isAddress, recoverTypedDataAddress, type Address, type Hex } from "viem";
import { canonicalJson } from "./receipts.ts";

export type BuildPolicy = {
  order: string; chainId: number; contract: string; buyer: string; providers: string[];
  suppliers: string[]; disclosure: "local" | "shared"; revision: number;
  priceLimit: string; gasLimit: string; deadline: number; maxAgeMs: number;
};
export type ComputeOffer = {
  order: string; buyer: string; provider: string; supplier: string; quoteId: string;
  quoteRevision: number; priceWei: string; supplierWei: string; gasWei: string;
  observed: number; free: number; queue: number; etaMs: number;
  expires: number; leaseUntil: number; resource: string; failure: string;
};
export type SignedOffer = { terms: ComputeOffer; signature: string };

export const computeIdentity = (input: unknown) => keccak256(stringToBytes(canonicalJson(input)));
const uint = (s: string) => {
  if (typeof s !== "string" || !/^(0|[1-9]\d{0,77})$/.test(s) || BigInt(s) >= 1n << 256n) throw Error("Invalid wei");
  return BigInt(s);
};
const positive = (n: number) => Number.isSafeInteger(n) && n > 0;
export function typedOffer(policy: BuildPolicy, terms: ComputeOffer) {
  return {
    domain: { name: "CreditChain Build", version: "1", chainId: policy.chainId, verifyingContract: policy.contract as Address },
    primaryType: "ComputeOffer",
    types: { ComputeOffer: [{ name: "order", type: "bytes32" }, { name: "terms", type: "bytes32" }] },
    message: { order: policy.order as Hex, terms: computeIdentity(terms) },
  } as const;
}

/** Read-only. Only the caller's pinned policy defines the allowed addresses. */
export async function previewBuild(p: BuildPolicy, bids: SignedOffer[], now: number) {
  if (!positive(now) || ![p.revision,p.chainId,p.maxAgeMs,p.deadline].every(positive) ||
      !/^0x[a-f0-9]{64}$/.test(p.order) || !isAddress(p.contract) ||
      ![p.buyer,...p.providers,...p.suppliers].every(x=>isAddress(x)) || bids.length>32) throw Error("Invalid policy");
  const cap = uint(p.priceLimit), gas = uint(p.gasLimit);
  const results = await Promise.all(bids.map(async bid => {
    const t = bid.terms, rejected: string[] = [];
    try {
      const a = await recoverTypedDataAddress({...typedOffer(p,t), signature:bid.signature as Hex});
      if (a.toLowerCase() !== t.provider.toLowerCase()) rejected.push("signature");
    } catch { rejected.push("signature"); }
    if (t.order !== p.order || t.buyer !== p.buyer || !t.quoteId || t.quoteRevision !== p.revision) rejected.push("identity");
    if (bids.filter(x=>x.terms.quoteId===t.quoteId).length!==1) rejected.push("duplicate");
    if (p.disclosure !== "shared" || !p.providers.includes(t.provider) || !p.suppliers.includes(t.supplier)) rejected.push("scope");
    if (![t.expires,t.leaseUntil,t.observed,t.etaMs].every(positive) || now<t.observed || now-t.observed>p.maxAgeMs ||
        now>=t.expires || t.leaseUntil<t.expires || now+t.etaMs>Math.min(t.leaseUntil,p.deadline)) rejected.push("window");
    if (!positive(t.free) || !Number.isSafeInteger(t.queue) || t.queue<0 || t.failure!=="refund" || !t.resource) rejected.push("capacity");
    const price=uint(t.priceWei), share=uint(t.supplierWei);
    if (!share || 2n*share>price || price>cap || uint(t.gasWei)>gas) rejected.push("limit");
    return { bid, rejected };
  }));
  const eligible=results.filter(r=>!r.rejected.length).map(r=>r.bid).sort((a,b)=>{
    const d=BigInt(a.terms.priceWei)-BigInt(b.terms.priceWei);
    return d===0n ? a.terms.etaMs-b.terms.etaMs : d<0n ? -1 : 1;
  });
  return {version:"build/1", selected:eligible[0]??null, fallback:eligible.slice(1), results};
}

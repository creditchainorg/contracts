/** Economic identity 1. Node inspection only. Never sign a payment with an identity key. */
import { createHash, createPublicKey, verify } from "node:crypto";

export type Passport = {
  operator: string; owner: string; recovery: string; nonce: string; signer: string; wallet: string;
  capabilities: string[]; roles: string[]; principal: number; perOrder: number; fees: number;
};
export type Change = { key: string; wallet: string; service: string; cap: number; until: number };
export type Event = {
  version: 1; id: string; seq: number; previous: string; at: number;
  type: "register"|"rotate"|"recover"|"migrate"|"delegate"|"remove"|"revoke";
  data: Passport|Change; evidence: string; signatures: string[];
};
function requireField(ok: unknown, name: string): asserts ok {
  if (!ok) throw new Error("Invalid economic identity " + name);
}
function exact(obj: object, names: string) {
  requireField(obj && Object.getPrototypeOf(obj)===Object.prototype &&
    Object.keys(obj).sort().join(" ")===names.split(" ").sort().join(" "), "fields");
}
const word = (s: unknown) => typeof s==="string" && /^[0-9a-f]{64}$/.test(s) && !/^0+$/.test(s);
const amount = (n: number) => Number.isSafeInteger(n) && n>=0;
const tag = (s: unknown) => typeof s==="string" && /^[a-z0-9_.:-]{1,96}$/.test(s);
function key(s: string) {
  requireField(typeof s==="string" && s.length===60, "public key");
  const raw=Buffer.from(s,"base64");
  const k=createPublicKey({key:raw,type:"spki",format:"der"});
  requireField(k.asymmetricKeyType==="ed25519" && k.export({type:"spki",format:"der"}).toString("base64")===s, "key encoding");
  return k;
}
const hash = (b: Uint8Array) => createHash("sha256").update(b).digest("hex");
const encode = (x: unknown) => Buffer.from(JSON.stringify(x));
export function agentId(p: Passport) {
  return hash(encode(["creditchain.agent/1",p.operator,p.owner,p.recovery,p.nonce]));
}
export function signingBytes(e: Event) {
  const p=e.data as Passport, x=e.data as Change;
  const data=e.type==="register"
    ? [p.operator,p.owner,p.recovery,p.nonce,p.signer,p.wallet,p.capabilities,p.roles,p.principal,p.perOrder,p.fees]
    : [x.key,x.wallet,x.service,x.cap,x.until];
  return encode(["creditchain.passport/1",e.id,e.seq,e.previous,e.at,e.type,data,e.evidence]);
}
export function eventId(e: Event) { return hash(signingBytes(e)); }

/** Anchors come from the custodian's latest checkpoint. A tip from the sender cannot establish freshness. */
export function inspectAgent(history: Event[], anchor: string, tip: string) {
  requireField(Array.isArray(history) && history.length>0 && history.length<=4096 && word(anchor) && word(tip),"history");
  const p=history[0].data as Passport;
  exact(p,"operator owner recovery nonce signer wallet capabilities roles principal perOrder fees");
  requireField(tag(p.operator) && word(p.wallet) && word(p.nonce) && agentId(p)===anchor,"anchor");
  for (const labels of [p.roles,p.capabilities]) {
    requireField(Array.isArray(labels) && labels.length>0 && labels.length<=32 &&
      labels.every(tag) && new Set(labels).size===labels.length,"roles");
  }
  requireField([p.principal,p.perOrder,p.fees].every(amount) && p.perOrder<=p.principal,"bounds");
  const known=new Set([p.owner,p.recovery,p.signer]);
  requireField(known.size===3,"custody");
  for (const k of known) key(k);
  let active=p.signer, wallet=p.wallet, previous="0".repeat(64), at=0, revoked=false;
  let delegation: Change|null=null;
  const wallets=new Set([wallet]);
  for (const [seq,e] of history.entries()) {
    exact(e,"version id seq previous at type data evidence signatures");
    requireField(!revoked && e.version===1 && e.seq===seq && e.id===anchor && previous===e.previous &&
      amount(e.at) && e.at>at && word(e.evidence),"chain");
    const required=[p.owner];
    if (seq===0) {
      requireField(e.type==="register","genesis");
      required.push(p.recovery,active);
    } else {
      const x=e.data as Change;
      exact(x,"key wallet service cap until");
      const changesKey=["rotate","recover","delegate"].includes(e.type);
      if (changesKey) {
        key(x.key);
        requireField(!known.has(x.key),"retired key");
        known.add(x.key);
      } else requireField(x.key==="","unexpected key");
      if (e.type!=="migrate") requireField(x.wallet==="","unexpected wallet");
      if (e.type!=="delegate") requireField(x.service==="" && x.cap===0 && x.until===0,"unexpected grant");
      switch (e.type) {
        case "rotate": case "recover":
          required.push(e.type==="recover" ? p.recovery : active,x.key);
          active=x.key; delegation=null; break;
        case "migrate":
          requireField(word(x.wallet) && !wallets.has(x.wallet),"wallet reuse");
          required.push(active); wallet=x.wallet; wallets.add(wallet); delegation=null; break;
        case "delegate":
          requireField(!delegation && p.capabilities.includes(x.service) && amount(x.cap) &&
            x.cap>0 && x.cap<=p.perOrder && amount(x.until) && x.until>e.at,"scope");
          required.push(active,x.key); delegation={...x}; break;
        case "remove":
          requireField(delegation,"missing grant"); delegation=null; break;
        case "revoke":
          revoked=true; delegation=null; break;
        default: throw Error("Unknown lifecycle transition");
      }
    }
    requireField(Array.isArray(e.signatures) && required.length===e.signatures.length,"quorum");
    const body=signingBytes(e);
    required.forEach((k,i)=>{
      const sig=e.signatures[i];
      requireField(typeof sig==="string" && sig.length===88,"signature size");
      const bytes=Buffer.from(sig,"base64");
      requireField(bytes.length===64 && bytes.toString("base64")===sig && verify(null,body,key(k),bytes),"signature");
    });
    previous=eventId(e);
    at=e.at;
  }
  requireField(previous===tip,"rollback");
  return {id:anchor,operator:p.operator,roles:[...p.roles],capabilities:[...p.capabilities],
    principal:p.principal,perOrder:p.perOrder,fees:p.fees,wallet,active:revoked ? null : active,
    delegation,revoked,at,tip,sequence:history.length-1};
}

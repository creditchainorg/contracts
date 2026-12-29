/** Enterprise v1. Pure Node verification for the local synthetic protocol. */
import {createHash,createPublicKey,verify} from 'node:crypto';
type Fields = Record<string,unknown>;
function check(x:unknown, message:string): asserts x { if (!x) throw Error(message); }
const word=(x:unknown)=>typeof x==='string' && /^[0-9a-f]{64}$/.test(x);
const id=(x:unknown)=>typeof x==='string' && /^[a-z][a-z0-9_-]{0,48}$/.test(x);
function object(x:unknown):Fields {
  check(x!==null && typeof x==='object' && Object.getPrototypeOf(x)===Object.prototype,'object');
  return x as Fields;
}
function exact(x:unknown,fields:string) {
  const o=object(x);
  check(Object.keys(o).sort().join(' ')===fields.split(' ').sort().join(' '),'fields');
  return o;
}
export function canonical(x:unknown):string {
  if(x===null || typeof x==='boolean' || typeof x==='string' || Number.isSafeInteger(x))return JSON.stringify(x);
  if(Array.isArray(x))return '['+x.map(canonical).join(',')+']';
  const o=object(x);
  return '{'+Object.keys(o).sort().map(k=>{
    check(/^[a-zA-Z0-9_-]+$/.test(k),'key');
    return JSON.stringify(k)+':'+canonical(o[k]);
  }).join(',')+'}';
}
export function digest(x:unknown){return createHash('sha256').update(canonical(x)).digest('hex');}
const names='enterprise_id charter_version charter_digest economic_purpose founding_members member_identities authorized_roles capability_requirements admission_policy withdrawal_policy authority_epoch decision_thresholds spending_limits working_capital_policy supplier_policy customer_acceptance_policy verification_requirements revenue_distribution reserve_policy dispute_policy succession_policy termination_policy privacy_policy effective_time expiry_conditions evidence_references';
function natural(x:unknown):number {
  check(typeof x==='number' && Number.isSafeInteger(x) && x>0,'positive integer');
  return x;
}
export function inspectCharter(raw:unknown) {
  const c=exact(raw,names);
  const {charter_digest,...content}=c;
  check(charter_digest===digest(content) && word(c.enterprise_id) && c.charter_version===1,'commitment');
  check(c.economic_purpose==='release' || c.economic_purpose==='reconciliation','purpose');
  const roles=object(c.authorized_roles), identities=object(c.member_identities);
  check(Object.keys(identities).length>=6 && Object.keys(identities).length===Object.keys(roles).length,'membership');
  const all=Object.values(identities);
  check(all.every(word) && new Set(all).size===all.length,'identities');
  check(Array.isArray(c.founding_members) && c.founding_members.length>=3 &&
    c.founding_members.every(k=>id(k) && Object.hasOwn(roles,k)) &&
    new Set(c.founding_members).size===c.founding_members.length,'founding members');
  const allowed=['owner','coordinate','treasury','verify','compile','assess','customer','supplier'];
  const seen=new Set<string>();
  for(const [name,r] of Object.entries(roles)){
    check(id(name) && Object.hasOwn(identities,name) && Array.isArray(r) && r.length===1 && allowed.includes(r[0]),'role separation');
    seen.add(r[0]);
  }
  check(allowed.every(r=>seen.has(r)),'capability gap');
  const caps=c.capability_requirements;
  check(Array.isArray(caps) && caps.length>=3 && caps.every(id) && new Set(caps).size===caps.length,'capabilities');
  const limits=exact(c.spending_limits,'funding gross fees per_order');
  check(natural(limits.gross)<=natural(limits.funding) && natural(limits.per_order)<=natural(limits.funding),'limits');
  natural(limits.fees);
  const gov=exact(c.decision_thresholds,'governance expenditure delivery');
  check(gov.governance===2 && gov.expenditure===2 && gov.delivery===2,'dual control');
  const shares=exact(c.revenue_distribution,'producer controller verifier');
  check(Object.values(shares).map(natural).reduce((a,b)=>a+b,0)===10000,'shares');
  check(natural(c.reserve_policy)<=natural(c.working_capital_policy),'capital');
  check(natural(c.expiry_conditions)>natural(c.effective_time) && natural(c.authority_epoch)===1,'lifetime');
  const policy: Record<string,string>={admission_policy:'consent-two-votes',withdrawal_policy:'retain-earned-rights',
    supplier_policy:'separate-payees',customer_acceptance_policy:'segregated',verification_requirements:'independent-replay',
    dispute_policy:'freeze-contested',succession_policy:'quorum-or-suspend',termination_policy:'zero-liabilities',privacy_policy:'role-and-project'};
  for(const k of Object.keys(policy))check(c[k]===policy[k],'unsupported policy');
  check(Array.isArray(c.evidence_references) && c.evidence_references.length>0 && c.evidence_references.every(word),'evidence');
  return charter_digest;
}
/** Check the externally pinned epoch, unique authorized signers and exact decision. */
export function verifyDecision(decision:unknown, keys:Record<string,string>, permit:string[], epoch:number, signatures:unknown) {
  const e=object(decision), signed=object(signatures);
  check(natural(e.epoch)===natural(epoch) && word(e.org) && word(e.prev) && id(e.kind),'decision scope');
  check(permit.length>0 && permit.length===Object.keys(signed).length && new Set(permit).size===permit.length,'threshold');
  const unique=new Set<string>();
  for(const who of permit) {
    const raw=keys[who],sig=signed[who];
    check(id(who) && typeof sig==='string' && typeof raw==='string','signer');
    const key=createPublicKey({key:Buffer.from(raw,'base64'),format:'der',type:'spki'});
    check(key.asymmetricKeyType==='ed25519' && key.export({format:'der',type:'spki'}).toString('base64')===raw,'key');
    const s=Buffer.from(sig,'base64');
    check(s.toString('base64')===sig && verify(null,Buffer.from(canonical(['creditchain.enterprise/1',decision])),key,s),'invalid approval');
    unique.add(raw);
  }
  check(unique.size===permit.length,'shared key');
  return digest({decision,signatures});
}

import {test} from 'node:test';
import assert from 'node:assert/strict';
import {generateKeyPairSync, sign} from 'node:crypto';
import {canonical,digest,inspectCharter,verifyDecision} from '../src/enterprise.ts';

const permit=['controller','review'];
const pairs=permit.map(()=>generateKeyPairSync('ed25519'));
const keys=Object.fromEntries(permit.map((name,i)=>[name,
  pairs[i].publicKey.export({format:'der',type:'spki'}).toString('base64')]));
const pin={org:digest('org'),prev:digest('earlier'),seq:7,notBefore:40};
const decision={org:pin.org,prev:pin.prev,seq:7,at:40,epoch:2,kind:'succeed',
  actors:permit,data:{prior:'lead',next:'ops',policy:'member',until:150}};
function approve(d:unknown) {
  const b=Buffer.from(canonical(['creditchain.enterprise/1',d]));
  return Object.fromEntries(permit.map((name,i)=>[name,sign(null,b,pairs[i].privateKey).toString('base64')]));
}
const signatures=approve(decision);
test('a dual approval binds the complete authorization and journal head',()=>{
  const commitment=digest({decision,signatures});
  assert.equal(verifyDecision(decision,keys,permit,2,signatures,pin),commitment);
  assert.equal(verifyDecision(decision,keys,permit,2,signatures),commitment);
  assert.throws(()=>verifyDecision({...decision,data:{...decision.data,next:'other'}},keys,permit,2,signatures,pin),/approval/);
  for(const edit of [{prev:digest('other')},{seq:6},{org:digest('other')},{notBefore:41}])
    assert.throws(()=>verifyDecision(decision,keys,permit,2,signatures,{...pin,...edit}),/journal pin/);
  assert.throws(()=>verifyDecision(decision,keys,permit,3,signatures,pin),/scope/);
});
test('matching signatures cannot authorize a different list of participants',()=>{
  for(const actors of [['review','controller'],['review'],['review','review'],['review','buyer']]){
    const d={...decision,actors};
    assert.throws(()=>verifyDecision(d,keys,permit,2,approve(d),pin),/actors/);
  }
  assert.throws(()=>verifyDecision(decision,keys,permit,2,{controller:signatures.controller},pin),/threshold/);
  const alias={controller:keys.controller,review:keys.controller};
  assert.throws(()=>verifyDecision(decision,alias,permit,2,{controller:signatures.controller,review:signatures.controller},pin),/shared key/);
});
test('ambiguous fields and unsupported encodings are rejected',()=>{
  for(const edit of [{extra:0},{at:0},{data:[]},{seq:0},{org:'0'.repeat(64)}]){
    const d={...decision,...edit};
    assert.throws(()=>verifyDecision(d,keys,permit,2,approve(d)));
  }
  assert.throws(()=>canonical(new Array(2)),/array/);
  assert.throws(()=>canonical({amount:2**53}));
  assert.throws(()=>verifyDecision(decision,keys,permit,2,{...signatures,review:signatures.review+' '},pin),/approval/);
});
const roles={owner:['owner'],lead:['coordinate'],controller:['treasury'],review:['verify'],
  build:['compile'],worker:['assess'],client:['customer'],merchant:['supplier']};
const members=Object.fromEntries(Object.keys(roles).map(k=>[k,digest(['identity',k])]));
const scope=digest('scope');
const charter={
  enterprise_id:digest(['firm/1',members,scope]),charter_version:1,member_identities:members,
  economic_purpose:'release',founding_members:['owner','lead','controller','review','build','worker'],
  authorized_roles:roles,capability_requirements:['compile','assess','verify'],evidence_references:[scope],
  spending_limits:{fees:10,gross:50,funding:80,per_order:40},working_capital_policy:800,reserve_policy:100,
  decision_thresholds:{governance:2,expenditure:2,delivery:2},revenue_distribution:{producer:6000,controller:2000,verifier:2000},
  authority_epoch:1,effective_time:20,expiry_conditions:120,admission_policy:'consent-two-votes',
  withdrawal_policy:'retain-earned-rights',supplier_policy:'separate-payees',customer_acceptance_policy:'segregated',
  verification_requirements:'independent-replay',dispute_policy:'freeze-contested',succession_policy:'quorum-or-suspend',
  termination_policy:'zero-liabilities',privacy_policy:'role-and-project'
};
const seal=(c:unknown)=>Object.assign({},c,{charter_digest:digest(c)});
test('enterprise and capability commitments are checked even after resealing the charter',()=>{
  assert.equal(inspectCharter(seal(charter)),digest(charter));
  const second={...charter,economic_purpose:'reconciliation',capability_requirements:['normalize','reconcile','verify']};
  assert.equal(inspectCharter(seal(second)),digest(second));
  for(const change of [{evidence_references:[digest('other')]},{enterprise_id:digest('other')},
    {member_identities:{...members,worker:digest('other')}},{economic_purpose:'reconciliation'},
    {capability_requirements:['compile','unrelated','verify']},{founding_members:['owner','lead','worker']},
    {decision_thresholds:{...charter.decision_thresholds,delivery:1}}])
    assert.throws(()=>inspectCharter(seal({...charter,...change})));
});

import {test} from 'node:test'
import assert from 'node:assert/strict'
import {generateKeyPairSync,sign} from 'node:crypto'
import {canonical} from '../src/enterprise.ts'
import {verifyCapitalApprovals} from '../src/capital.ts'

const pin={organization:'1'.repeat(64),prior:'2'.repeat(64),epoch:2,sequence:9,earliest:10,expiry:20,approvers:['ops','control']}
const event={seq:9,epoch:2,prev:pin.prior,order:'second',kind:'authorize',data:{cost:3200},actors:pin.approvers,at:12}
const keys:Record<string,string>={}, sig:Record<string,string>={}
for (const who of pin.approvers) {
  const {privateKey,publicKey}=generateKeyPairSync('ed25519')
  keys[who]=publicKey.export({format:'der',type:'spki'}).toString('base64')
  sig[who]=sign(null,Buffer.from(canonical(['creditchain.capital/1',{...event,organization:pin.organization}])),privateKey).toString('base64')
}
test('capital approvals bind amount to the exact signed position',()=>{
  assert.equal(verifyCapitalApprovals(event,pin,keys,sig),true)
  assert.throws(()=>verifyCapitalApprovals({...event,data:{cost:3201}},pin,keys,sig))
})
test('reject superseded epochs, removed members and expired approvals',()=>{
  for(const x of [{epoch:3},{expiry:11},{approvers:['ops']},{organization:'a'.repeat(64)}])
    assert.throws(()=>verifyCapitalApprovals(event,{...pin,...x},keys,sig))
})

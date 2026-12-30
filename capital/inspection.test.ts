import { test } from 'node:test'
import assert from 'node:assert/strict'
import {inspectPortfolioRight} from '../sdk/ts/src/capital.ts'
const address=(n:number)=>'0x'+String(n).repeat(40)
const offer={id:'0x'+'ad'.repeat(32),buyer:address(1),enterprise:address(2),holder:address(3),provider:address(3),
 faceWei:'550',advanceWei:'500',cashWei:'520',reserveWei:'20',otherReservedWei:'20',financingCostWei:'10',networkWei:'1',
 fundedAt:1,assignedAt:2,collectedAt:0,maturity:7,cutoff:4,asOf:6,revoked:false}
test('a pending collection is not available to another allocation',()=>{
 const r=inspectPortfolioRight(offer)
 assert.equal(r.providerCapitalWeiSeconds,'2000')
 assert.equal(r.providerNetCashFlowWei,'-511')
 assert.equal(r.providerSpendableWei,'480')
 assert.equal(r.pendingProviderWei,'550')
})
test('a collection is credited once and capital-time stops accruing',()=>{
 const r=inspectPortfolioRight({...offer,cashWei:'1070',collectedAt:7,asOf:20})
 assert.equal(r.providerSpendableWei,'1030')
 assert.equal(r.providerNetCashFlowWei,'39')
 assert.equal(r.providerCapitalWeiSeconds,'2500')
 assert.equal(r.customerBackingWei,'0')
})
test('ordinary collection preserves title',()=>{
 const r=inspectPortfolioRight({...offer,assignedAt:0,holder:offer.enterprise,maturity:0,collectedAt:2,financingCostWei:'0',networkWei:'0'})
 assert.equal(r.providerPrincipalWei,'0')
 assert.equal(r.providerNetCashFlowWei,'0')
})
test('reject inconsistent snapshots',()=>{
 for(const patch of [{assignedAt:0},{assignedAt:4},{assignedAt:-2},{collectedAt:5},{collectedAt:7},
  {holder:offer.enterprise},{cashWei:'39'},{advanceWei:'060'},{maturity:0},{revoked:true},
  {maturity:4},{provider:offer.buyer},{networkWei:String(2n**256n)}])
    assert.throws(()=>inspectPortfolioRight({...offer,...patch}))
})

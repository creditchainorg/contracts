import test from 'node:test'
import assert from 'node:assert/strict'
import {inspectFundedRight} from '../sdk/ts/src/capital.ts'

const paid = {
  id:'0x'+'13'.repeat(32), buyer:'0x'+'01'.repeat(20), enterprise:'0x'+'02'.repeat(20), holder:'0x'+'03'.repeat(20),
  faceWei:'3000', laterWei:'3400', fundedWei:'6400', remainingWei:'0', saleWei:'2800',
  firstAccepted:true, laterAccepted:true, transferable:true, disputed:false, collected:true, returned:false,
  maturity:45, asOf:100,
}

test('assignment is outside the customer charge', () => {
  const v=inspectFundedRight(paid)
  assert.deepEqual(v.paidByCustomer,{enterpriseWei:'3400',providerWei:'3000',refundWei:'0'})
  assert.equal(v.financingPaidByProviderWei,'2800')
  assert.equal(v.fullyDistributed,true)
})
test('escrow preserves the earned claim when the second stage fails', () => {
  const v=inspectFundedRight({...paid,laterAccepted:false,returned:true,collected:false,remainingWei:'3000'})
  assert.equal(v.paidByCustomer.refundWei,'3400')
  assert.equal(v.pendingFaceWei,'3000')
  assert.equal(v.fullyDistributed,false)
})
test('irreconcilable snapshots cannot be reported as closed', () => {
  for (const invalid of [{fundedWei:'9200'},{saleWei:'0'},{remainingWei:'1'},{disputed:true},{asOf:44},
      {buyer:paid.holder},{holder:paid.enterprise},{firstAccepted:false},{laterAccepted:false},{returned:true},
      {transferable:false},{saleWei:'-1'},{faceWei:'01'},{collected:'yes'}]) {
    assert.throws(()=>inspectFundedRight({...paid,...invalid} as typeof paid))
  }
})

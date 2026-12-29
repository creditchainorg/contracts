import { test } from "node:test";
import assert from "node:assert/strict";
import { inspectSession } from "../src/session.ts";
test("session credits count once and remain liabilities until withdrawn",()=>{
  const row={order:"0x"+"ae".repeat(32),paidProviderWei:"85",paidSupplierWei:"0",claimProviderWei:"0",claimSupplierWei:"15"};
  const account={session:"0x"+"22".repeat(32),fundedWei:"120",lockedWei:"0",buyerReturnedWei:"20",buyerClaimWei:"0",orders:[row]};
  assert.equal(inspectSession(account).fullyDistributed,false);
  assert.equal(inspectSession({...account,orders:[{...row,paidSupplierWei:"15",claimSupplierWei:"0"}]}).fullyDistributed,true);
  assert.throws(()=>inspectSession({...account,orders:[row,row]}));
  assert.throws(()=>inspectSession({...account,buyerClaimWei:"1"}));
  assert.throws(()=>inspectSession({...account,lockedWei:"01"}));
});

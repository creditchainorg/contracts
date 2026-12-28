import { test } from "node:test";
import assert from "node:assert/strict";
import { generatePrivateKey, privateKeyToAccount } from "viem/accounts";
import { computeIdentity, typedOffer, previewBuild } from "../src/exchange.ts";
test("compute offers bind exact domain, scope, terms, revision and expiry",async()=>{
  const key=privateKeyToAccount(generatePrivateKey()), provider=key.address;
  const order=computeIdentity({compiler:"solc",scope:"sample"});
  const p={order,chainId:42,contract:provider,buyer:provider,providers:[provider],suppliers:[provider],
    disclosure:"shared" as const,revision:2,priceLimit:"100",gasLimit:"5",deadline:400,maxAgeMs:30};
  const terms={order,buyer:provider,provider,supplier:provider,quoteId:"abc",quoteRevision:2,priceWei:"60",supplierWei:"4",gasWei:"3",
    observed:100,free:1,queue:0,etaMs:25,expires:120,leaseUntil:300,resource:"one",failure:"refund"};
  const bid={terms,signature:await key.signTypedData(typedOffer(p,terms))};
  assert.deepEqual((await previewBuild(p,[bid],110)).selected,bid);
  for(const change of [{chainId:43},{revision:1},{suppliers:[]},{disclosure:"local" as const},{priceLimit:"59"}])
    assert.equal((await previewBuild({...p,...change},[bid],110)).selected,null);
  assert.equal((await previewBuild(p,[bid],120)).selected,null);
  assert.equal((await previewBuild(p,[{...bid,terms:{...terms,priceWei:"55"}}],110)).selected,null);
  assert.equal((await previewBuild(p,[bid,bid],110)).selected,null);
});

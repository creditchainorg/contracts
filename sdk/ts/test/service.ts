import { test } from "node:test";
import assert from "node:assert/strict";
import { toHex } from "viem";
import { generatePrivateKey, privateKeyToAccount } from "viem/accounts";
import { serviceOfferHash, previewService, prepareServiceOrder } from "../src/service.ts";

const bytes=(n:number,size=32)=>toHex(n,{size});
const acct=privateKeyToAccount(generatePrivateKey());
const p={chainId:42,genesis:bytes(1),contract:bytes(2,20),buyer:bytes(3,20),mandate:bytes(4),
  workflow:bytes(5),providers:[acct.address],suppliers:[bytes(6,20)],
  principalCap:"24000",grossCap:"11000",feeCap:"500",shared:true,revision:1,deadline:200};
const quote={id:bytes(7),stage:bytes(8),provider:acct.address,supplier:p.suppliers[0],reserve:"6000",
  price:"4000",share:"2000",expiry:180,lease:bytes(9),outputSpec:bytes(10),revision:1,
  validUntil:150,slot:"one",observed:100};
test("service offer binds all terms and policy",async()=>{
  const signature=await acct.signMessage({message:{raw:serviceOfferHash(p,quote)}});
  const signed={quote,signature};
  const result=await previewService(p,[signed],125);
  assert.equal(result.eligible[0]?.id,quote.id);
  for (const changed of [{workflow:bytes(99)},{genesis:bytes(99)},{principalCap:"5500"},
      {grossCap:"10500"},{shared:false},{providers:[]},{revision:42}])
    assert.equal((await previewService({...p,...changed},[signed],125)).eligible.length,0);
  for (const changed of [{outputSpec:bytes(99)},{lease:bytes(99)},{share:"1800"},{command:"unsupported"}])
    assert.equal((await previewService(p,[{quote:{...quote,...changed},signature}],125)).eligible.length,0);
  assert.equal((await previewService(p,[signed],150)).eligible.length,0);
  assert.equal((await previewService(p,[signed,signed],120)).eligible.length,0);
});
test("SDK builds exact consent request and rejects unsupported routes",()=>{
  const input={id:p.workflow,token:"ephemeral",brief:{scope:"local"},mandate:p};
  for(const mode of ["local","buy"] as const)
    assert.deepEqual(prepareServiceOrder(input,mode),{...input,mode,consent:true});
  assert.throws(()=>prepareServiceOrder(input,"deploy" as "buy"));
});

import { previewQueue, queueSpec } from "../src/queue.ts";
test("schedule pin rejects repricing and graph substitution without reserving capacity",async()=>{
  const spec={version:"queue/1",jobs:[{job:"a",value:40}],minimumGain:10,cutoffMs:250};
  const outputSpec=queueSpec(spec);
  assert.equal(outputSpec,queueSpec({minimumGain:10,cutoffMs:250,jobs:[{value:40,job:"a"}],version:"queue/1"}));
  const offer={...quote,outputSpec};
  const signature=await acct.signMessage({message:{raw:serviceOfferHash(p,offer)}});
  const signed={quote:offer,signature};
  assert.equal((await previewQueue(p,[signed],125,outputSpec)).eligible.length,1);
  assert.equal((await previewQueue(p,[signed],150,outputSpec)).eligible.length,0);
  assert.equal((await previewQueue(p,[{...signed,quote:{...offer,price:"3000"}}],125,outputSpec)).eligible.length,0);
  const changed=queueSpec({...spec,jobs:[{job:"a",value:41}]});
  const reviewed=await previewQueue(p,[signed],125,changed);
  assert.deepEqual(reviewed.results[0]?.rejected,["queue"]);
  assert.equal(reviewed.eligible.length,0);
  for (const bad of [Infinity,1.1,Number.MAX_SAFE_INTEGER+1,undefined,new Array(3)])
    assert.throws(()=>queueSpec({minimumGain:bad}));
});

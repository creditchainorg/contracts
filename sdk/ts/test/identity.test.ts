import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync, sign } from "node:crypto";
import { agentId, signingBytes, eventId, inspectAgent, type Event } from "../src/identity.ts";

test("economic passport requires custody proofs and a current pinned tip",()=>{
  const keys=Array.from({length:3},()=>generateKeyPairSync("ed25519"));
  const [owner,recovery,signer]=keys.map(k=>k.publicKey.export({type:"spki",format:"der"}).toString("base64"));
  const data={operator:"operator",owner,recovery,signer,nonce:"a".repeat(64),wallet:"b".repeat(64),
    capabilities:["compile"],roles:["buyer"],principal:100,perOrder:20,fees:5};
  const id=agentId(data);
  const e:Event={version:1,id,seq:0,previous:"0".repeat(64),at:1,type:"register",data,evidence:"e".repeat(64),signatures:[]};
  e.signatures=keys.map(k=>sign(null,signingBytes(e),k.privateKey).toString("base64"));
  const tip=eventId(e);
  assert.equal(inspectAgent([e],id,tip).active,signer);
  assert.throws(()=>inspectAgent([e],id,id));
  assert.throws(()=>inspectAgent([e,e],id,tip));
  assert.throws(()=>inspectAgent([{...e,data:{...data,principal:101}}],id,tip));
  assert.throws(()=>inspectAgent([{...e,signatures:e.signatures.slice(1)}],id,tip));
});

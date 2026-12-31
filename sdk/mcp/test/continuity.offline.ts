import assert from "node:assert/strict";
import {Client} from "@modelcontextprotocol/sdk/client/index.js";
import {InMemoryTransport} from "@modelcontextprotocol/sdk/inMemory.js";
import {standards, continuityPreview} from "@creditchain/agents";
import {createServer} from "../src/server.ts";

const server=createServer({rpc:"http://127.0.0.1:1",relayFee:0n,vault:standards.agentMandateVault,allowMainnet:false});
const client=new Client({name:"custody-reader",version:"1"});
const [a,b]=InMemoryTransport.createLinkedPair();
await Promise.all([client.connect(a),server.connect(b)]);
try {
  const name="continuity_review";
  assert((await client.listTools()).tools.find(t=>t.name===name)?.annotations?.readOnlyHint);
  const base={reviewer:"120",engineer:"0",buyer:"0",fulfiller:"0",escrow:"880",
    spent:"9",pending:"11",held:"0",disposition:"pending" as const};
  const call=(patch:Record<string,string>)=>client.callTool({name,arguments:{...base,...patch}});
  const result=await call({});
  const parsed=JSON.parse((result.content as {text:string}[])[0].text);
  assert.deepEqual(parsed,continuityPreview(base));
  assert.deepEqual(parsed,{reviewerDue:"0",engineerDue:"180",contingent:"700",headroom:"20",authorized:false,finality:"unchecked"});
  for (const [field,val] of [["held","21"],["reviewer","0"],["escrow","0880"],["engineer","180"],["buyer","700"]])
    assert((await call({[field]:val})).isError);
  console.log("Verified MCP and SDK against a lost reviewer acknowledgment and five invalid changes");
} finally {await client.close();await server.close()}

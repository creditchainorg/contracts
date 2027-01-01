// A real MCP client talks to the server over an in-memory transport, against a local chain with the
// standards deployed (see ../ts/test/chain.test.ts). Skipped when that chain is not running.
import { generateKeyPairSync, sign } from "node:crypto";
import { agentId, signingBytes, eventId, type Event } from "@creditchain/agents/identity";
import { test } from "node:test";
import assert from "node:assert/strict";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { createPublicClient, createWalletClient, http, parseEther, type PublicClient } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { Mandates, standards } from "@creditchain/agents";
import { createServer } from "../src/server.ts";

const RPC = process.env.SDK_TEST_RPC ?? "http://127.0.0.1:18547";
// Public anvil development keys: local test chains only.
const OWNER = "0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80" as const;
const AGENT = "0x8b3a350cf5c34c9194ca85829a2df0ec3153be0318b5e2d3348e872092edffba" as const;
const RELAYER = "0x92db14e403b83dfe3df233f83dfa3a0d7096f21ca9b0d6d6b8d88b2b4ec1564e" as const;
const SHOP = "0x000000000000000000000000000000000000c0fe";

const publicClient = createPublicClient({ transport: http(RPC) }) as PublicClient;
let up = false;
try {
  up = (await publicClient.getBytecode({ address: standards.agentMandateVault })) !== undefined;
} catch {}

async function connect(env: { agent?: `0x${string}`; relayer?: `0x${string}`; payLimit?: bigint }) {
  const server = createServer({ rpc: RPC, agentKey: env.agent, relayerKey: env.relayer, relayFee: env.relayer ? 1000n : 0n, vault: standards.agentMandateVault, payLimit: env.payLimit, allowMainnet: false });
  const [a, b] = InMemoryTransport.createLinkedPair();
  const client = new Client({ name: "test", version: "1" });
  await Promise.all([server.connect(a), client.connect(b)]);
  return client;
}
const text = (r: any) => r.content[0].text as string;

test("lists its tools", { skip: !up && "no local chain" }, async () => {
  const client = await connect({});
  const names = (await client.listTools()).tools.map((t) => t.name).sort();
  assert.deepEqual(names, ["agent_passport_inspect", "capital_allocation_inspect", "compute_offer_preview", "continuity_review", "contracts", "custody_review", "escape_status", "funded_right_inspect", "industrial_savings_review", "industry_order_preview", "mandate_pay", "mandate_sign", "mandate_status", "procurement_preview", "queue_offer_preview", "receipt_hash", "service_offer_preview", "session_account_inspect", "supply_budget_review"]);
  const custody = Array.from({length: 3}, () => generateKeyPairSync("ed25519"));
  const [owner,recovery,signer] = custody.map(k=>k.publicKey.export({format:"der",type:"spki"}).toString("base64"));
  const data = {operator:"lab",owner,recovery,signer,nonce:"a".repeat(64),wallet:"b".repeat(64),
    capabilities:["compile"],roles:["provider"],principal:50,perOrder:10,fees:1};
  const anchor = agentId(data);
  const event: Event = {version:1,id:anchor,type:"register",data,at:1,seq:0,previous:"0".repeat(64),evidence:"c".repeat(64),signatures:[]};
  event.signatures = custody.map(k=>sign(null, signingBytes(event), k.privateKey).toString("base64"));
  const passport = (tip:string)=>client.callTool({name:"agent_passport_inspect",arguments:{anchor,tip,history:[event]}});
  assert.equal(JSON.parse(text(await passport(eventId(event)))).active,signer);
  assert.equal((await passport(anchor)).isError,true);
  const right = {id:"0x"+"11".repeat(32), enterprise:"0x"+"12".repeat(20), buyer:"0x"+"13".repeat(20),
    holder:"0x"+"14".repeat(20), faceWei:"3000", laterWei:"3400", fundedWei:"6400", remainingWei:"3000", saleWei:"2800",
    firstAccepted:true, laterAccepted:true, transferable:true, disputed:false, collected:false, returned:false,
    maturity:600, asOf:300};
  const previewRight = await client.callTool({name:"funded_right_inspect", arguments:right});
  assert.equal(JSON.parse(text(previewRight)).pendingFaceWei, "3000");
  const unsupported = await client.callTool({name:"funded_right_inspect", arguments:{...right, collected:true}});
  assert.equal(unsupported.isError, true);
  const session = await client.callTool({name:"session_account_inspect",arguments:{
    session:"0x"+"11".repeat(32),fundedWei:"101",lockedWei:"11",buyerReturnedWei:"10",buyerClaimWei:"0",
    orders:[{order:"0x"+"12".repeat(32),paidProviderWei:"68",paidSupplierWei:"0",claimProviderWei:"0",claimSupplierWei:"12"}]}});
  assert.equal(JSON.parse(text(session)).claimsWei, "12");
  assert.equal(JSON.parse(text(session)).fullyDistributed, false);
  const preview=await client.callTool({name:"compute_offer_preview",arguments:{
    policy:{order:"0x"+"12".repeat(32),contract:SHOP,buyer:SHOP,providers:[],suppliers:[],chainId:1,revision:1,
      priceLimit:"100",gasLimit:"50",deadline:Date.now()+10000,maxAgeMs:1000,disclosure:"local"},bids:[]}});
  assert.equal(JSON.parse(text(preview)).selected,null);
  const service=await client.callTool({name:"service_offer_preview",arguments:{
    policy:{chainId:42,genesis:"0x"+"12".repeat(32),contract:SHOP,buyer:"0x"+"33".repeat(20),
      workflow:"0x"+"44".repeat(32),mandate:"0x"+"45".repeat(32),providers:[],suppliers:[],
      principalCap:"24000",grossCap:"11000",feeCap:"500",shared:false,revision:1,
      deadline:Math.floor(Date.now()/1000)+60},offers:[]}});
  assert.deepEqual(JSON.parse(text(service)),{version:"service/1",eligible:[],results:[]});
  const queue=await client.callTool({name:"queue_offer_preview",arguments:{expectedSpec:"0x"+"55".repeat(32),
    policy:{chainId:42,genesis:"0x"+"12".repeat(32),contract:SHOP,buyer:"0x"+"33".repeat(20),
      workflow:"0x"+"44".repeat(32),mandate:"0x"+"45".repeat(32),providers:[],suppliers:[],
      principalCap:"24000",grossCap:"11000",feeCap:"500",shared:false,revision:1,
      deadline:Math.floor(Date.now()/1000)+60},offers:[]}});
  assert.deepEqual(JSON.parse(text(queue)),{version:"service/1",eligible:[],results:[],expectedSpec:"0x"+"55".repeat(32)});
  const result = await client.callTool({
    name: "procurement_preview",
    arguments: {
      job: {
        id: "one", deployment: "isolated", work: "compile", input: "source", settings: "pinned",
        dependencies: "tree", schema: "1", evidence: "rebuild", scope: "one",
        privacy: "local", providers: ["provider"], tools: ["work"], reward: 1000,
        deadlineMs: 1000, maximumWei: "100", gasWei: "10", failureTerms: "refund",
      },
      offers: [{ route: "market", provider: "provider", tools: ["work"], available: true,
        latencyMs: 50, successBps: 9900, resourceCost: 5, feeWei: "75", gasWei: "10" }],
      reservedWei: "50", elapsedMs: 0,
    },
  });
  const planned = JSON.parse(text(result));
  assert.equal(planned.chosen, "decline");
  assert.deepEqual(planned.choices[0].blocked, ["private", "mandate"]);
});

test("an agent pays within its mandate through a relayer, and is refused outside it", { skip: !up && "no local chain" }, async () => {
  const owner = createWalletClient({ transport: http(RPC), account: privateKeyToAccount(OWNER), chain: { id: await publicClient.getChainId() } as any });
  const agentAddress = privateKeyToAccount(AGENT).address;
  const mandates = new Mandates(publicClient);
  const id = await mandates.create(owner as any, { agent: agentAddress, amount: parseEther("1"), perTxMax: parseEther("0.1"), maxRelayFee: 1000n });

  const reader = await connect({});
  const status = JSON.parse(text(await reader.callTool({ name: "mandate_status", arguments: { mandateId: id.toString() } })));
  assert.equal(status.agent, agentAddress);
  assert.equal(status.thisServerIsTheAgent, false);

  const noKey = await reader.callTool({ name: "mandate_pay", arguments: { mandateId: id.toString(), recipient: SHOP, amount: "1" } });
  assert.equal(noKey.isError, true);
  assert.match(text(noKey), /No AGENT_PRIVATE_KEY/);

  const client = await connect({ agent: AGENT, relayer: RELAYER, payLimit: parseEther("0.5") });
  const before = await publicClient.getBalance({ address: SHOP });
  const paid = await client.callTool({ name: "mandate_pay", arguments: { mandateId: id.toString(), recipient: SHOP, amount: parseEther("0.05").toString(), purpose: "inference: 812 tokens", url: "https://api.example/v1/infer" } });
  assert.equal(paid.isError, undefined, text(paid));
  const result = JSON.parse(text(paid));
  assert.equal(result.status, "success");
  assert.equal(result.relayed, true);
  assert.equal(result.receipt.purpose, "inference: 812 tokens");
  assert.equal((await publicClient.getBalance({ address: SHOP })) - before, parseEther("0.05"));
  assert.equal((await publicClient.getBalance({ address: agentAddress })) > 0n, true); // anvil-funded, untouched by relaying

  const tooMuch = await client.callTool({ name: "mandate_pay", arguments: { mandateId: id.toString(), recipient: SHOP, amount: parseEther("0.2").toString() } });
  assert.equal(tooMuch.isError, true);
  assert.match(text(tooMuch), /can pay at most/);

  const overLocal = await client.callTool({ name: "mandate_pay", arguments: { mandateId: id.toString(), recipient: SHOP, amount: parseEther("0.6").toString() } });
  assert.match(text(overLocal), /PAY_LIMIT/);

  const signed = JSON.parse(text(await client.callTool({ name: "mandate_sign", arguments: { mandateId: id.toString(), recipient: SHOP, amount: "7" } })));
  assert.match(signed.signature, /^0x[0-9a-f]{130}$/);
  assert.equal(signed.authorization.amount, "7");
});

test("receipt_hash is order-independent", { skip: !up && "no local chain" }, async () => {
  const client = await connect({});
  const a = JSON.parse(text(await client.callTool({ name: "receipt_hash", arguments: { document: { b: 1, a: 2 } } })));
  const b = JSON.parse(text(await client.callTool({ name: "receipt_hash", arguments: { document: { a: 2, b: 1 } } })));
  assert.equal(a.hash, b.hash);
  assert.equal(a.canonical, '{"a":2,"b":1}');
});

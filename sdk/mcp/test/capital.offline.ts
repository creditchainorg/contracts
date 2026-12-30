// Standalone client test with no access to any chain.
import assert from 'node:assert/strict'
import {Client} from '@modelcontextprotocol/sdk/client/index.js'
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js'
import {standards} from '@creditchain/agents'
import {createServer} from '../src/server.ts'
const server=createServer({rpc:'http://127.0.0.1:1',relayFee:0n,vault:standards.agentMandateVault,allowMainnet:false})
const client=new Client({name:'offline-capital',version:'1'})
const [a,b]=InMemoryTransport.createLinkedPair()
await Promise.all([server.connect(a),client.connect(b)])
try {
 const name='capital_allocation_inspect'
 const tool=(await client.listTools()).tools.find(t=>t.name===name)
 assert.equal(tool?.annotations?.readOnlyHint,true)
 const args={id:'0x'+'ad'.repeat(32),buyer:'0x'+'11'.repeat(20),enterprise:'0x'+'22'.repeat(20),
   holder:'0x'+'33'.repeat(20),provider:'0x'+'33'.repeat(20),faceWei:'550',advanceWei:'500',
   cashWei:'520',reserveWei:'20',otherReservedWei:'20',financingCostWei:'10',networkWei:'1',
   fundedAt:1,assignedAt:2,collectedAt:0,maturity:7,cutoff:4,asOf:6,revoked:false}
 const row=await client.callTool({name,arguments:args})
 assert.equal(JSON.parse((row.content as any[])[0].text).providerCapitalWeiSeconds,'2000')
 assert.equal((await client.callTool({name,arguments:{...args,revoked:true}})).isError,true)
 console.log('Bounded capital snapshot verified. Conflicting title rejected.')
} finally {await client.close();await server.close()}

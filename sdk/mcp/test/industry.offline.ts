// Standalone client test with no access to any chain.
import assert from 'node:assert/strict'
import {Client} from '@modelcontextprotocol/sdk/client/index.js'
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js'
import {standards} from '@creditchain/agents'
import {createServer} from '../src/server.ts'
const server=createServer({rpc:'http://127.0.0.1:1',relayFee:0n,vault:standards.agentMandateVault,allowMainnet:false})
const client=new Client({name:'offline-industry',version:'1'})
const [a,b]=InMemoryTransport.createLinkedPair()
await Promise.all([server.connect(a),client.connect(b)])
try {
 const name='industry_order_preview'
 const tool=(await client.listTools()).tools.find(t=>t.name===name)
 assert.equal(tool?.annotations?.readOnlyHint,true)
 const args={face:'1000',advance:'930',enterpriseCost:'910',financingCost:'20',value:'1200',alternative:'60',price:'1100',financed:true}
 const call=async(price:string)=>client.callTool({name,arguments:{...args,price}})
 const row=async(price:string)=>JSON.parse(((await call(price)).content as any[])[0].text)
 assert.deepEqual((await row('1100')).priceRange,['981','1139'])
 assert.deepEqual((await row('970')).refused,['enterprise'])
 assert.deepEqual((await row('1150')).refused,['customer'])
 assert.equal((await call('-10')).isError,true)
 console.log('Read-only industrial price interval and refusals verified')
} finally {await client.close();await server.close()}

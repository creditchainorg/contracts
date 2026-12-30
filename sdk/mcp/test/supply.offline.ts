// Standalone client test with no access to any chain.
import assert from 'node:assert/strict'
import {Client} from '@modelcontextprotocol/sdk/client/index.js'
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js'
import {standards} from '@creditchain/agents'
import {createServer} from '../src/server.ts'
const server=createServer({rpc:'http://127.0.0.1:1',relayFee:0n,vault:standards.agentMandateVault,allowMainnet:false})
const client=new Client({name:'offline-supply',version:'1'})
const [a,b]=InMemoryTransport.createLinkedPair()
await Promise.all([server.connect(a),client.connect(b)])
try {
 const name='supply_budget_review'
 const tool=(await client.listTools()).tools.find(t=>t.name===name)
 assert.equal(tool?.annotations?.readOnlyHint,true)
 const args={value:'2400',alternative:'520',handling:'60',fees:'0',committed:'10',maximum:'1830',reserve:'20',cash:'1850'}
 const call=async(price:string)=>client.callTool({name,arguments:{...args,price}})
 const row=async(price:string)=>JSON.parse(((await call(price)).content as any[])[0].text)
 assert.deepEqual((await row('1760')).refused,[])
 assert.deepEqual((await row('1820')).refused,['outside-option','mandate','reserve'])
 assert.equal((await call('-2')).isError,true)
 console.log('Read-only supply review passed')
} finally {await client.close();await server.close()}

import assert from 'node:assert/strict'
import {Client} from '@modelcontextprotocol/sdk/client/index.js'
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js'
import {standards} from '@creditchain/agents'
import {createServer} from '../src/server.ts'

const server=createServer({rpc:'http://127.0.0.1:1',relayFee:0n,vault:standards.agentMandateVault,allowMainnet:false})
const client=new Client({name:'receipt-check',version:'1'})
const [a,b]=InMemoryTransport.createLinkedPair()
await Promise.all([server.connect(a),client.connect(b)])
try {
  const name='receipt_hash'
  const tools=(await client.listTools()).tools
  assert.equal(tools.length,19)
  assert.equal(tools.find(t=>t.name==='continuity_review')?.annotations?.readOnlyHint,true)
  assert.equal(tools.find(t=>t.name==='custody_review')?.annotations?.readOnlyHint,true)
  assert.equal(tools.find(t=>t.name===name)?.annotations?.readOnlyHint,true)
  async function check(document:unknown) {
    const reply=await client.callTool({name,arguments:{document}})
    assert(!reply.isError)
    return JSON.parse((reply.content as {text:string}[])[0].text)
  }
  const left=await check({z:[1,true,'x'],a:{n:null}})
  const right=await check({a:{n:null},z:[1,true,'x']})
  assert.equal(left.canonical,'{"a":{"n":null},"z":[1,true,"x"]}')
  assert.equal(left.hash,right.hash)
  for(const document of [null,1,false,'x',[1,2]]) {
    assert((await client.callTool({name,arguments:{document}})).isError)
  }
  console.log('Receipt hash verified with nested JSON, key ordering, '+tools.length+' registered tools and five invalid document shapes')
} finally {
  await client.close()
  await server.close()
}

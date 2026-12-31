import assert from 'node:assert/strict'
import {Client} from '@modelcontextprotocol/sdk/client/index.js'
import {InMemoryTransport} from '@modelcontextprotocol/sdk/inMemory.js'
import {standards, industrialPreview} from '@creditchain/agents'
import {createServer} from '../src/server.ts'

const server=createServer({rpc:'http://127.0.0.1:1',relayFee:0n,vault:standards.agentMandateVault,allowMainnet:false})
const user=new Client({name:'neutral-engineering',version:'1'})
const [caller, service]=InMemoryTransport.createLinkedPair()
await Promise.all([server.connect(service),user.connect(caller)])
try {
  const name='industrial_savings_review'
  const tool=(await user.listTools()).tools.find(t=>t.name===name)
  assert.equal(tool?.annotations?.readOnlyHint,true)
  const terms={fallback:'2040',proposed:'1030',acquisition:'90',production:'350',reviewPay:'120',
    reviewCost:'80',relayPay:'50',relayCost:'30',price:'700',shareBps:'7000',mandate:'900',
    pricing:'fixed' as const,route:'shared' as const}
  async function call(patch:Record<string,string>) {
    const reply=await user.callTool({name,arguments:{...terms,...patch}})
    assert(!reply.isError)
    return JSON.parse((reply.content as {text:string}[])[0].text)
  }
  assert.deepEqual(await call({}),{floor:'521',ceiling:'900',price:'700',buyer:'220',prime:'180',
    reviewer:'40',relay:'20',combined:'460',refused:[],authorization:false})
  assert.equal((await call({pricing:'share'})).price,'707')
  assert.equal((await call({proposed:'2040'})).ceiling,'-91')
  assert.equal((await call({production:'730'})).floor,'901')
  assert.deepEqual((await call({relayCost:'55'})).refused,['relay'])
  assert.deepEqual((await call({acquisition:'310'})).refused,['fallback'])
  for(const price of ['01','1.2','-1','1e3',(1n<<256n).toString()]) {
    assert.throws(()=>industrialPreview({...terms,price}))
    assert((await user.callTool({name,arguments:{...terms,price}})).isError)
  }
  console.log('Verified F01-F06 and five invalid prices without signing')
} finally { await user.close();await server.close() }

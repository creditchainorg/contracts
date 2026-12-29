/** Verification only. Callers must independently verify receipts and select the required actors. */
import {canonical} from './enterprise.ts'
import {createPublicKey,verify} from 'node:crypto'

export interface CapitalPosition {
  organization: string
  prior: string
  epoch: number
  sequence: number
  earliest: number
  expiry: number
  approvers: readonly string[]
}
export interface CapitalMove {
  seq: number
  prev: string
  epoch: number
  actors: string[]
  at: number
  kind: string
  order: string
  data: Record<string,unknown>
}
export function verifyCapitalApprovals(e: CapitalMove, pin: CapitalPosition, keys: Record<string,string>,
  signatures: Record<string,string>): true {
  const word=(s:string)=>typeof s==='string' && /^[0-9a-f]{64}$/.test(s) && !/^0+$/.test(s)
  if (!word(pin.organization)||!word(pin.prior)||pin.prior!==e.prev||
     ![e.epoch,e.seq,e.at,pin.expiry,pin.earliest].every(n=>Number.isSafeInteger(n)&&n>0)||
     e.seq!==pin.sequence||e.epoch!==pin.epoch||e.at<pin.earliest||e.at>pin.expiry)
    throw Error('outside pinned scope')
  const expected=pin.approvers
  if (!Array.isArray(expected)||expected.length<2||new Set(expected).size!==expected.length||
      canonical(expected)!==canonical(e.actors)||Object.keys(signatures).length!==expected.length)
    throw Error('approval policy')
  const msg=Buffer.from(canonical(['creditchain.capital/1',{...e,organization:pin.organization}]))
  const distinct=new Set<string>()
  for (const actor of expected) {
    if(!/^[a-z][a-z0-9_-]{0,48}$/.test(actor)||!Object.hasOwn(signatures,actor)||!Object.hasOwn(keys,actor))
      throw Error('unknown actor')
    const raw=keys[actor], key=createPublicKey({key:Buffer.from(raw,'base64'),format:'der',type:'spki'})
    const signature=Buffer.from(signatures[actor],'base64')
    if(key.asymmetricKeyType!=='ed25519'||key.export({type:'spki',format:'der'}).toString('base64')!==raw||
       signature.toString('base64')!==signatures[actor]||signature.length!==64||!verify(null,msg,key,signature))
      throw Error('invalid approval')
    distinct.add(raw)
  }
  if(distinct.size!==expected.length)throw Error('common authority')
  return true
}

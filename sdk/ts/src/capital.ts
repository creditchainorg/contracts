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

/** Arithmetic projection of a finalized FundedRight v1 snapshot.
 * No RPC, signature or spending authority. Authenticate the exact source,
 * immutable terms, block and independently observed receipts separately.
 */
export interface FundedPosition {
  id: string
  enterprise: string
  buyer: string
  holder: string
  faceWei: string
  laterWei: string
  fundedWei: string
  remainingWei: string
  saleWei: string
  firstAccepted: boolean
  laterAccepted: boolean
  transferable: boolean
  disputed: boolean
  collected: boolean
  returned: boolean
  maturity: number
  asOf: number
}

export function inspectFundedRight(position: FundedPosition) {
  const need = (good: boolean) => { if (!good) throw Error("Invalid funded position") }
  const natural = (value: string) => {
    need(typeof value === "string" && /^(0|[1-9]\d{0,77})$/.test(value))
    return BigInt(value)
  }
  const address = (x: string) => {
    need(typeof x === "string" && /^0x[0-9a-f]{40}$/i.test(x) && BigInt(x) > 0n)
    return x.toLowerCase()
  }
  const {id, maturity, asOf, transferable, collected, returned, firstAccepted, laterAccepted, disputed} = position
  need(typeof id === "string" && /^0x[0-9a-f]{64}$/i.test(id) && BigInt(id) > 0n)
  need([maturity, asOf].every(x => Number.isSafeInteger(x) && x >= 0))
  need([transferable, collected, returned, firstAccepted, laterAccepted, disputed].every(x => typeof x === "boolean"))
  const holder = address(position.holder)
  const buyer = address(position.buyer)
  const original = address(position.enterprise)
  need(holder !== buyer && buyer !== original)
  const face = natural(position.faceWei), later = natural(position.laterWei)
  need(face > 0n && later > 0n && (face >> 128n) === 0n && (later >> 128n) === 0n)
  need(natural(position.fundedWei) === face + later)
  const sale = natural(position.saleWei)
  const assigned = holder !== original
  need(assigned ? transferable && firstAccepted && sale > 0n && sale <= face : sale === 0n)
  need(firstAccepted === (maturity > 0))
  need(!laterAccepted || (firstAccepted && !returned))
  need(!disputed || (firstAccepted && !collected))
  need(!collected || (firstAccepted && asOf >= maturity))
  const enterpriseWei = (laterAccepted ? later : 0n) + (collected && !assigned ? face : 0n)
  const providerWei = collected && assigned ? face : 0n
  const refundWei = returned ? later + (firstAccepted ? 0n : face) : 0n
  const locked = face + later - enterpriseWei - providerWei - refundWei
  need(locked === natural(position.remainingWei))
  return {version:1, id, holder, assigned, pendingFaceWei:String(firstAccepted && !collected ? face : 0n),
    lockedWei:String(locked), fullyDistributed:locked === 0n,
    paidByCustomer:{enterpriseWei:String(enterpriseWei), providerWei:String(providerWei), refundWei:String(refundWei)},
    financingPaidByProviderWei:String(sale), evidence:"caller-supplied snapshot, accounting only"}
}

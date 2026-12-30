/** Read-only industrial order inspection. Callers must authenticate the final block and all terms. */
export type EngineeringRequest = {
  version: 'creditchain.engineering/1'
  id: string
  customer: string
  agent: string
  family: 'build' | 'upgrade' | 'repair'
  inputDigest: string
  acceptanceDigest: string
  budget: number
  deadline: number
  reuse: boolean
}
export function requestCommitments(task: EngineeringRequest) {
  if (task.version !== 'creditchain.engineering/1' || !['build','upgrade','repair'].includes(task.family) ||
      ![task.customer,task.agent,task.id].every(v=>typeof v==='string' && /^[a-zA-Z][a-zA-Z0-9_-]{0,47}$/.test(v)) ||
      ![task.inputDigest,task.acceptanceDigest].every(v=>typeof v==='string' && /^[a-f0-9]{64}$/.test(v) && !/^0+$/.test(v)) ||
      ![task.budget,task.deadline].every(n=>Number.isSafeInteger(n) && n>0) || typeof task.reuse!=='boolean') {
    throw new Error('Invalid engineering task')
  }
  // Project a fixed allowlist. Inputs, reservations and credentials remain local.
  const {version,id,customer,agent,family,inputDigest,acceptanceDigest,budget,deadline,reuse}=task
  return {version,id,customer,agent,family,inputDigest,acceptanceDigest,budget,deadline,reuse}
}

export type IndustryTerms = {
  face:string; advance:string; enterpriseCost:string; financingCost:string
  value:string; alternative:string; price:string; financed:boolean
}
export function previewIndustryOrder(t:IndustryTerms) {
  const values=[t.face,t.advance,t.enterpriseCost,t.financingCost,t.value,t.alternative,t.price]
  if(typeof t.financed!=='boolean'||!values.every(v=>typeof v==='string' && /^(0|[1-9][0-9]{0,76})$/.test(v))) throw Error('Unsigned decimal units required')
  const [face,advance,spend,cost,value,option,price]=values.map(BigInt)
  if(t.financed ? (advance<spend||advance>face||advance===0n) : (advance!==0n||cost!==0n)) throw Error('Inconsistent financing')
  const discount=t.financed?face-advance:0n
  const gains=[value-price-option,price-spend-discount,discount-cost]
  const min=spend+discount+1n,max=value-option-1n
  const refused=['customer','enterprise','capital'].filter((_,i)=> (i<2||t.financed) && gains[i]<=0n)
  return {projected:gains.map(String),discount:String(discount),net:String(value-option-spend-cost),refused,
    priceRange:min<=max&&(!t.financed||gains[2]>0n)?[String(min),String(max)]:null,
    authority:'preview only'}
}

export function inspectIndustryRight(flags:number) {
  if(!Number.isSafeInteger(flags)||flags<1||flags>511||!(flags&1)) throw Error('Unknown right')
  const has=(mask:number)=>!!(flags&mask)
  if((has(2)&&(!has(128)||has(4))) || (has(16)&&(!has(8)||!has(6))) ||
     (has(32)&&(!has(16)||has(64))) || (has(64)&&!has(8)) ||
     (has(256)&&has(2|4|8|16|32|64))) throw Error('Inconsistent right')
  return {holder:has(128)?null:has(4)?'financier':'enterprise',
    outcome:has(32)?'accepted':has(64)?'refunded':has(8)?'reserved':'unfunded service',
    lockedPriceMicro:has(8)&&!has(32|64)?(has(2)?1070:1100):0,
    lockedFaceMicro:has(128)?0:1000,authority:'verify canonical flags, holder and receipts'}
}

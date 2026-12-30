import { strict as a } from 'node:assert'
import { requestCommitments, previewIndustryOrder as quote, inspectIndustryRight as claim } from '../src/industry.ts'
const x={face:'1000',advance:'930',enterpriseCost:'910',financingCost:'20',value:'1200',alternative:'60',price:'1100',financed:true}
a.deepEqual(quote(x).projected,['40','120','50'])
a.deepEqual(quote(x).priceRange,['981','1139'])
a.deepEqual(quote({...x,price:'970'}).refused,['enterprise'])
a.deepEqual(quote({...x,price:'1150'}).refused,['customer'])
a.deepEqual(quote({...x,price:'1070',advance:'0',financingCost:'0',financed:false}).projected,['70','160','0'])
a.equal(quote({...x,alternative:'270'}).priceRange,null)
a.deepEqual(quote({...x,advance:'990'}).refused,['capital'])
for(const advance of ['NaN','-1','9.1','1e3','001','1001','909'])a.throws(()=>quote({...x,advance}))
for(const f of [0,3,5|2|128,9|16,3|128|8|16|32|64,512,1.5])a.throws(()=>claim(f))
a.equal(claim(1|4|8|16|32).holder,'financier')
a.equal(claim(1|4|8|16|64|128).holder,null)
a.equal(claim(1|2|128|8).lockedPriceMicro,1070)
const t={version:'creditchain.engineering/1' as const,id:'build-1',agent:'buy',customer:'alice',family:'build' as const,
 acceptanceDigest:'a'.repeat(64),inputDigest:'b'.repeat(64),deadline:5,budget:20,reuse:false}
const p={...t,privateSource:'never released'}
a.deepEqual(requestCommitments(p),t)
a.throws(()=>requestCommitments({...p,inputDigest:'bad'}))
console.log('Industrial orders, confidentiality, pricing and title verified')

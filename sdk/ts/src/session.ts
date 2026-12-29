/** Read-only accounting of finalized session movements. No chain or signing access.
 * Verify the receipt and storage proofs separately before relying on these amounts.
 */
export type SessionAccount = {
  session: string;
  fundedWei: string;
  lockedWei: string;
  buyerReturnedWei: string;
  buyerClaimWei: string;
  orders: Array<{
    order: string;
    paidProviderWei: string;
    paidSupplierWei: string;
    claimProviderWei: string;
    claimSupplierWei: string;
  }>;
};
export function inspectSession(a: SessionAccount) {
  const units=(s:string)=>{
    if (typeof s!=="string" || !/^(0|[1-9][0-9]{0,77})$/.test(s) || BigInt(s)>=2n**256n)
      throw Error("Expected canonical decimal wei");
    return BigInt(s);
  };
  const id=(s:string)=>{
    if (typeof s!=="string" || !/^0x[0-9a-fA-F]{64}$/.test(s) || BigInt(s)===0n)
      throw Error("Invalid identifier");
    return s.toLowerCase();
  };
  const session=id(a.session);
  const funded=units(a.fundedWei), locked=units(a.lockedWei), returned=units(a.buyerReturnedWei);
  let claims=units(a.buyerClaimWei), provider=0n, supplier=0n;
  const seen=new Set<string>();
  if (!funded || !Array.isArray(a.orders) || a.orders.length<1 || a.orders.length>16)
    throw Error("Invalid inventory");
  for (const entry of a.orders) {
    const order=id(entry.order);
    if (seen.has(order)) throw Error("Repeated order");
    seen.add(order);
    provider+=units(entry.paidProviderWei);
    supplier+=units(entry.paidSupplierWei);
    claims+=units(entry.claimProviderWei)+units(entry.claimSupplierWei);
  }
  if (provider+supplier+returned+claims+locked!==funded) throw Error("Unreconciled principal");
  return {session,orders:seen.size,providerWei:String(provider),supplierWei:String(supplier),
    claimsWei:String(claims),fullyDistributed:claims===0n && locked===0n,verifiedOnChain:false};
}

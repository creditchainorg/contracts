/** Exact whole-unit preview. No key access, market discovery or transaction side effects. */
export type IndustrialTerms = {
  fallback: string; proposed: string; acquisition: string; production: string;
  reviewPay: string; reviewCost: string; relayPay: string; relayCost: string;
  mandate: string; price: string; shareBps: string; route: "direct" | "shared";
  pricing: "fixed" | "share";
};

function units(s: string): bigint {
  if (typeof s !== "string" || !/^(0|[1-9][0-9]{0,77})$/.test(s) || BigInt(s) >= 1n << 256n)
    throw Error("canonical uint256 required");
  return BigInt(s);
}

export function industrialPreview(t: IndustrialTerms) {
  const fields = ["fallback","proposed","acquisition","production","reviewPay","reviewCost",
    "relayPay","relayCost","mandate","price","shareBps"] as const;
  if (!["direct","shared"].includes(t.route) || !["fixed","share"].includes(t.pricing) ||
      Object.keys(t).length !== fields.length + 2) throw Error("unsupported terms");
  const [old, next, h, c, review, reviewCost, relay, relayCost, cap, offer, bps] = fields.map(k=>units(t[k]));
  if (bps > 10000n || (t.route === "direct" && (relay !== 0n || relayCost !== 0n)))
    throw Error("route or share incompatible");
  const saving = old - next;
  const floor = c + review + relay + 1n;
  const ceiling = saving - h - 1n < cap ? saving - h - 1n : cap;
  const contingent = saving > 0n ? saving * bps / 10000n : 0n;
  const price = t.pricing === "fixed" ? offer : contingent < cap ? contingent : cap;
  const buyer = saving - h - price;
  const prime = price - floor + 1n;
  const refused: string[] = [];
  if (buyer < 1n) refused.push("fallback");
  if (price > cap) refused.push("mandate");
  if (prime < 1n) refused.push("prime");
  if (review <= reviewCost) refused.push("reviewer");
  if (t.route === "shared" && relay <= relayCost) refused.push("relay");
  return {floor:String(floor), ceiling:String(ceiling), price:String(price),
    buyer:String(buyer), prime:String(prime), reviewer:String(review-reviewCost),
    relay:String(relay-relayCost), combined:String(saving-h-c-reviewCost-relayCost),
    refused, authorization:false as const};
}

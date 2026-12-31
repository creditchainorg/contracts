/** Read-only projection of a synthetic planning claim. Never decides finality. */
export type Continuity = {
  escrow: string; reviewer: string; engineer: string; buyer: string; fulfiller: string;
  disposition: "pending" | "completed" | "refunded" | "awarded" | "winding-down";
  spent: string; pending: string; held: string;
};
export function continuityPreview(p: Continuity) {
  const unit = (s: string) => {
    if (typeof s !== "string" || !/^(0|[1-9][0-9]{0,3})$/.test(s)) throw Error("invalid amount");
    return Number(s);
  };
  const r = 120 - unit(p.reviewer), a = 180 - unit(p.engineer);
  const f = unit(p.fulfiller), b = unit(p.buyer), escrow = unit(p.escrow);
  const remaining = 40 - unit(p.spent) - unit(p.pending) - unit(p.held);
  if (![0,120].includes(r) || ![0,180].includes(a) || remaining < 0) throw Error("claim or exposure");
  const contingent = p.disposition === "pending" ? 700 : 0;
  if (escrow !== r + a + contingent || f+b !== 700-contingent) throw Error("unbalanced");
  switch (p.disposition) {
    case "refunded": case "winding-down": if (b !== 700) throw Error("buyer"); break;
    case "completed": if (f !== 700) throw Error("fulfiller"); break;
    case "pending": case "awarded": break;
    default: throw Error("decision");
  }
  return {reviewerDue:String(r), engineerDue:String(a), contingent:String(contingent),
    headroom:String(remaining), authorized:false, finality:"unchecked"};
}

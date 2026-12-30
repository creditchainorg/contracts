import { sha256, stringToBytes } from "viem";

export type Milestone = {
  case: "integrated" | "base" | "replace" | "refund" | "decline";
  order: string;
  plan: string;
  manifest: string;
  use: string;
  verdict: "accept" | "reject" | "decline";
};
export type Budget = {
  value: string; alternative: string; handling: string; price: string;
  fees: string; committed: string; maximum: string; reserve: string; cash: string;
};

function uint(value: string): bigint {
  if (typeof value !== "string" || !/^(0|[1-9][0-9]{0,77})$/.test(value) || BigInt(value) >= (1n << 256n)) {
    throw new Error("Expected an unsigned decimal amount");
  }
  return BigInt(value);
}

/** Portable content commitment. Authenticate the signed request and the proof separately. */
export function supplyRoot(m: Milestone): string {
  const { case: scenario, manifest, order, plan, use, verdict } = m;
  if (!["base", "integrated", "replace", "decline", "refund"].includes(scenario) ||
      verdict !== (scenario === "decline" ? "decline" : scenario === "refund" ? "reject" : "accept")) {
    throw new Error("Inconsistent result");
  }
  for (const id of [manifest, order, plan, use]) {
    if (typeof id !== "string" || !/^[0-9a-f]{64}$/.test(id) || /^0+$/.test(id)) throw new Error("Missing commitment");
  }
  return sha256(stringToBytes(JSON.stringify({ case: scenario, manifest, order, plan, use, verdict }))).slice(2);
}

/** Buyer-only preview. All nine amounts must use the same unit. No RPC, key or approval. */
export function supplyPreview(b: Budget) {
  const debit = uint(b.price) + uint(b.fees) + uint(b.handling);
  const exposure = debit + uint(b.committed);
  const benefit = uint(b.value) - uint(b.alternative) - debit;
  const refused: string[] = [];
  if (benefit <= 0n) refused.push("outside-option");
  if (exposure > uint(b.maximum)) refused.push("mandate");
  if (exposure + uint(b.reserve) > uint(b.cash)) refused.push("reserve");
  return { debit: debit.toString(), exposure: exposure.toString(), benefit: benefit.toString(), refused };
}

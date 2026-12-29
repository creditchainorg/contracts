import { computeIdentity } from "./exchange.ts";
import { previewService, type ServiceMandate, type ServiceOffer } from "./service.ts";

/** Hash a buyer-pinned schedule specification. Use integers for time and value.
 * Encode large accounting quantities as decimal strings, never floats.
 */
export function queueSpec(spec: Record<string, unknown>) {
  function check(item: unknown, depth: number): void {
    if (depth > 32) throw Error("Queue nesting limit");
    if (item === null || typeof item === "string" || typeof item === "boolean" || Number.isSafeInteger(item)) return;
    if (Array.isArray(item)) {
      if (Object.keys(item).length !== item.length) throw Error("Sparse queue");
      for (const x of item) check(x, depth + 1);
    } else if (typeof item === "object" && Object.getPrototypeOf(item) === Object.prototype) {
      for (const x of Object.values(item)) check(x, depth + 1);
    } else throw Error("Unsafe queue value");
  }
  if (!spec || Object.getPrototypeOf(spec) !== Object.prototype || !Object.keys(spec).length)
    throw Error("Empty queue specification");
  check(spec, 0);
  return computeIdentity(spec);
}

/** A local read-only comparison. Scope is per offer. The wallet checks
 * pending exposure, fee limits, leases and the current network separately.
 */
export async function previewQueue(policy: ServiceMandate, offers: ServiceOffer[], now: number, expectedSpec: string) {
  if (!/^0x[\da-fA-F]{64}$/.test(expectedSpec) || BigInt(expectedSpec) === 0n) throw Error("Invalid queue commitment");
  const snapshot = structuredClone(offers);
  const review = await previewService(structuredClone(policy), snapshot, now);
  review.results.forEach((r, i) => {
    if (snapshot[i]!.quote.outputSpec?.toLowerCase() !== expectedSpec.toLowerCase()) r.rejected.push("queue");
  });
  return { ...review, eligible: review.eligible.filter(r => !r.rejected.length), expectedSpec };
}

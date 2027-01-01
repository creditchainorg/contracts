/**
 * Offline reader for the custody/17.1 planning profile. Supports a deliberately
 * narrow set of commands. Unknown transitions cannot be displayed as a verdict.
 * Authenticate the header and checkpoint outside the untrusted document.
 */
type Data = Record<string, unknown>;
export type CustodyPin = { root: string; checkpoint: string; seq: number };
const text = new TextEncoder();
function check(ok: unknown, error: string): asserts ok {
  if (!ok) throw Error(error);
}
function object(v: unknown): Data {
  check(v !== null && typeof v === "object" && !Array.isArray(v), "object");
  return v as Data;
}
function string(v: unknown): string {
  check(typeof v === "string", "string");
  return v;
}
function keys(x: Data, names: string) {
  check(wire(Object.keys(x).sort()) === wire(names ? names.split(" ") : []), "fields");
}
function wire(v: unknown, depth = 0): string {
  check(depth <= 18, "depth");
  if (Array.isArray(v)) return "[" + v.map(q => wire(q, depth + 1)).join(",") + "]";
  if (v && typeof v === "object") {
    const o = object(v);
    return "{" + Object.keys(o).sort().map(k => wire(k) + ":" + wire(o[k], depth + 1)).join(",") + "}";
  }
  check(v === null || typeof v === "boolean" || Number.isSafeInteger(v) ||
    (typeof v === "string" && /^[ -~]{0,2048}$/.test(v)), "scalar");
  return JSON.stringify(v);
}
async function digest(x: unknown) {
  const bytes = new Uint8Array(await crypto.subtle.digest("SHA-256", text.encode(wire(x))));
  return Array.from(bytes, v => v.toString(16).padStart(2, "0")).join("");
}
function unpack(encoded: unknown, size: number) {
  const value = string(encoded);
  const raw = atob(value);
  check(raw.length === size && btoa(raw) === value, "base64");
  return Uint8Array.from(raw, v => v.charCodeAt(0));
}
const parties = ["R", "J", "F", "buyer"] as const;
type Creditor = typeof parties[number];
function creditor(x: unknown): x is Creditor {
  return parties.some(r => r === x);
}

export async function readCustody(raw: string, pin: CustodyPin) {
  check(typeof raw === "string" && raw.length > 0 && raw.length <= 200000, "length");
  check(pin && Number.isSafeInteger(pin.seq) && pin.seq > 0 && pin.seq <= 96, "pin");
  const b = object(JSON.parse(raw));
  check(wire(b) === raw, "encoding");
  keys(b, "events header");
  const h = object(b.header);
  keys(h, "active ceiling charter deadline funding keys license need network order profile purpose resource scale unit version");
  const list = b.events;
  check(Array.isArray(list) && list.length === pin.seq, "stale or incomplete");
  check(h.version === "custody/17.1" && h.charter === "c17.1" && h.network === "private-direct" &&
    h.profile === "sheet" && h.unit === "micro-CCC" && h.scale === 1e12 && h.funding === 1000 &&
    h.deadline === 24 && h.purpose === "planning" && h.ceiling === 2550 &&
    (h.active === "A" || h.active === "B") && /^[a-z0-9-]{1,64}$/.test(string(h.order)) &&
    /^[0-9a-f-]{36}$/.test(string(h.resource)) && [h.license,h.need].every(x => /^[a-f0-9]{64}$/.test(string(x))),
    "profile");
  const root = await digest(h);
  check(root === pin.root, "outside root");
  const ids = object(h.keys);
  keys(ids, "A B F J R W bank buyer checker clock east newcomer north rail rival west");
  check(new Set(Object.values(ids)).size === Object.keys(ids).length, "conflict");
  const directory = new Map<string,CryptoKey>();
  for (const [name,key] of Object.entries(ids)) {
    directory.set(name, await crypto.subtle.importKey("spki", unpack(key,44), "Ed25519", false, ["verify"]));
  }
  async function signature(name: string, value: unknown, sig: unknown) {
    const publicKey = directory.get(name);
    check(publicKey && await crypto.subtle.verify("Ed25519", publicKey, unpack(sig,64), text.encode(wire(value))), "signature");
  }
  const paid = {R:0, J:0, F:0, buyer:0};
  const due = {R:120, J:180, F:0, buyer:0};
  const old = {extra:0, pending:11, spent:9};
  const state = {
    active:string(h.active), declined:[] as string[], disabled:[], dispute:null,
    due, enrolled:{} as Record<string,number>, freeze:0, generation:7, held:1000,
    limit:40, mandate:null, old, paid, pending:null as string | null,
    phase:"open", pool:700, review:0, term:12, tick:0, work:null as string | null
  };
  function pay(who: Creditor) {
    check(due[who] > 0 && due[who] <= state.held, "claim");
    state.held -= due[who];
    paid[who] += due[who];
    due[who] = 0;
    if (!state.held) state.phase = "closed";
  }
  let prior = root;
  const used = new Set<string>();
  for (const [i,row] of list.entries()) {
    keys(object(row), "cmd proofs seal state");
    const cmd = object(row.cmd), proofs = object(row.proofs), d = object(cmd.data);
    keys(cmd, "action data generation id order prior root seq");
    check(cmd.seq === i+1 && cmd.prior === prior && cmd.order === h.order && cmd.root === root &&
      cmd.generation === state.generation, "predecessor");
    const id = string(cmd.id);
    check(/^[a-z0-9-]{1,48}$/.test(id) && !used.has(id), "duplicate");
    used.add(id);
    await signature("bank", {cmd, proofs, state:row.state}, row.seal);
    const signed = Object.keys(proofs);
    for (const r of signed) {
      check(r !== "W" && r !== "bank", "role");
      await signature(r, cmd, proofs[r]);
    }
    function requireRoles(...names: string[]) {
      check(names.every(n => signed.includes(n)), "consent");
    }
    check((i === 0) === (cmd.action === "fund") && state.phase !== "closed", "sequence");
    if (cmd.action !== "withdraw") check(state.phase === "open", "terminal");
    switch (cmd.action) {
      case "fund":
        keys(d, "");
        requireRoles("R","J","buyer",state.active);
        break;
      case "reserve":
        keys(d, "attempt");
        requireRoles("R");
        check(!state.pending && due.R === 120 && /^[a-z0-9-]{1,32}$/.test(string(d.attempt)), "pending");
        state.pending = string(d.attempt);
        break;
      case "proof":
        keys(d, "attempt outcome");
        requireRoles("rail");
        check(d.outcome === "included" && d.attempt === state.pending && state.pending, "inclusion");
        pay("R");
        state.pending = null;
        break;
      case "admit":
      case "activate": {
        const name = string(d.candidate);
        requireRoles("buyer",name);
        check(["east","west","north"].filter(s => signed.includes(s)).length >= 2, "quorum");
        check(["A","B","rival","newcomer"].includes(name) && name !== state.active, "candidate");
        if (cmd.action === "admit") {
          keys(d, "candidate capability challenge conflict recovery scope until");
          check(d.capability === h.need && d.challenge === prior && d.conflict === false &&
            d.recovery === "own-key" && d.scope === "planning" && typeof d.until === "number" &&
            d.until > state.tick && d.until <= 24, "eligibility");
          state.enrolled[name] = d.until;
        } else {
          keys(d, "candidate statement");
          check(!state.pending && state.enrolled[name] > state.tick, "membership");
          check(wire(d.statement) === wire(state), "incomplete predecessor");
          state.term = state.enrolled[name];
          state.active = name;
          state.generation++;
        }
        break;
      }
      case "decline": {
        keys(d, "candidate");
        const name = string(d.candidate);
        requireRoles(name);
        check(Object.hasOwn(state.enrolled, name) && name !== state.active, "membership");
        delete state.enrolled[name];
        state.declined.push(name);
        break;
      }
      case "deliver": {
        keys(d, "work");
        const work = object(d.work);
        keys(work, "cost drawing job options parts prior purpose source stock");
        requireRoles("F","buyer","checker",state.active);
        check(!state.pending && work.job === h.need && work.prior === h.license &&
          work.purpose === h.purpose && typeof work.cost === "number" && work.cost >= 0 &&
          work.cost <= h.ceiling && /^[0-9a-f]{64}$/.test(string(work.drawing)), "work");
        state.work = await digest(work);
        due.F = state.pool;
        state.pool = 0;
        state.phase = "wind-down";
        break;
      }
      case "exit":
        keys(d, "");
        requireRoles("buyer");
        due.buyer = state.pool;
        state.pool = 0;
        state.phase = "wind-down";
        break;
      case "withdraw": {
        keys(d, "creditor");
        const r = d.creditor;
        check(creditor(r) && !(r === "R" && state.pending), "destination");
        requireRoles(r);
        pay(r);
        break;
      }
      default: throw Error("unsupported transition");
    }
    check(wire(row.state) === wire(state), "contradicted balance");
    prior = await digest(row);
  }
  check(prior === pin.checkpoint, "equivocation");
  return {
    checkpoint:prior, held:state.held, minimumHeld:state.held-(state.pending ? due.R : 0),
    paid, due, contingent:state.pool, generation:state.generation, phase:state.phase,
    headroom:40-old.extra-old.pending-old.spent, maySign:false, currentAuthority:false,
    observation:"historical direct receipt only"
  } as const;
}

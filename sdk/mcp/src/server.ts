#!/usr/bin/env node
/**
 * creditchain-agents-mcp — lets an AI agent pay within an ERC-AGM mandate, and nothing more.
 *
 * The agent's key lives in this server's environment. It is a *mandate* key: the chain lets it
 * spend only what its owner granted, at the rate and to the recipients the owner allowed, until
 * the owner revokes it. With a relayer configured, the key holds no coins at all — it only signs.
 *
 * Environment:
 *   CREDITCHAIN_RPC        RPC URL (default: Argos testnet)
 *   AGENT_PRIVATE_KEY      the mandate's agent key (needed to pay or sign)
 *   RELAYER_PRIVATE_KEY    optional: submits the agent's signed payments and pays gas
 *   RELAY_FEE              fee per relayed payment, in the mandate asset's smallest unit (default 0)
 *   MANDATE_VAULT          vault address (default: the ERC-AGM v2 reference vault)
 *   PAY_LIMIT              optional extra local cap per payment, smallest unit
 *   CREDITCHAIN_ALLOW_MAINNET=1   required before it will touch CreditChain mainnet (pre-audit)
 */
import { previewIndustryOrder, supplyPreview, industrialPreview, continuityPreview, readCustody } from "@creditchain/agents";
import { inspectFundedRight, inspectPortfolioRight } from "@creditchain/agents/capital";
import { inspectSession } from "@creditchain/agents/session";
import { inspectAgent, type Event as PassportEvent } from "@creditchain/agents/identity";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { z } from "zod";
import {
  createPublicClient,
  createWalletClient,
  http,
  isAddress,
  type Address,
  type Hex,
  type PublicClient,
} from "viem";
import { privateKeyToAccount } from "viem/accounts";
import {
  Mandates,
  planPurchase,
  previewBuild,
  previewService,
  previewQueue,
  QuantumEscape,
  canonical,
  canonicalJson,
  makeReceipt,
  mlDsaPrecompiles,
  receiptHash,
  standards,
  type Receipt,
  type SpendAuthorization,
} from "@creditchain/agents";

export interface Config {
  rpc: string;
  agentKey?: Hex;
  relayerKey?: Hex;
  relayFee: bigint;
  vault: Address;
  payLimit?: bigint;
  allowMainnet: boolean;
}

const CREDITCHAIN_MAINNET = 2026042405;

export function configFromEnv(env: NodeJS.ProcessEnv = process.env): Config {
  return {
    rpc: env.CREDITCHAIN_RPC ?? "https://testnet.creditchain.org",
    agentKey: env.AGENT_PRIVATE_KEY as Hex | undefined,
    relayerKey: env.RELAYER_PRIVATE_KEY as Hex | undefined,
    relayFee: BigInt(env.RELAY_FEE ?? "0"),
    vault: (env.MANDATE_VAULT as Address | undefined) ?? standards.agentMandateVault,
    payLimit: env.PAY_LIMIT ? BigInt(env.PAY_LIMIT) : undefined,
    allowMainnet: env.CREDITCHAIN_ALLOW_MAINNET === "1",
  };
}

const json = (value: unknown) => ({
  content: [
    {
      type: "text" as const,
      text: JSON.stringify(value, (_k, v) => (typeof v === "bigint" ? v.toString() : v), 2),
    },
  ],
});

const refuse = (message: string) => ({ isError: true, content: [{ type: "text" as const, text: message }] });

const amount = z.string().regex(/^[0-9]+$/, "a whole number of the asset's smallest unit");
const address = z.string().refine((s) => isAddress(s), "an 0x address");

export function createServer(config: Config): McpServer {
  const publicClient = createPublicClient({ transport: http(config.rpc) }) as PublicClient;
  const mandates = new Mandates(publicClient, config.vault);
  const escape = new QuantumEscape(publicClient);
  const agent = config.agentKey ? privateKeyToAccount(config.agentKey) : undefined;
  const relayer = config.relayerKey ? privateKeyToAccount(config.relayerKey) : undefined;

  async function chainCheck(): Promise<string | undefined> {
    const id = await publicClient.getChainId();
    if (id === CREDITCHAIN_MAINNET && !config.allowMainnet) {
      return "Refusing CreditChain mainnet: these contracts are not audited yet. Set CREDITCHAIN_ALLOW_MAINNET=1 to override.";
    }
    return undefined;
  }

  async function authorize(input: {
    mandateId: string;
    recipient: string;
    amount: string;
    purpose?: string;
    url?: string;
  }): Promise<{ auth: SpendAuthorization; signature: Hex; receipt: Receipt } | string> {
    if (!agent) return "No AGENT_PRIVATE_KEY configured: this server can read mandates but not pay.";
    const blocked = await chainCheck();
    if (blocked) return blocked;
    const id = BigInt(input.mandateId);
    const value = BigInt(input.amount);
    if (config.payLimit !== undefined && value > config.payLimit) {
      return `Refused: ${value} is above this server's PAY_LIMIT of ${config.payLimit}.`;
    }
    const m = await mandates.get(id);
    if (m.agent.toLowerCase() !== agent.address.toLowerCase()) {
      return `Mandate ${id} belongs to agent ${m.agent}, not to this server's key ${agent.address}.`;
    }
    const fee = relayer ? config.relayFee : 0n;
    const spendable = await mandates.spendableNow(id);
    if (value + fee > spendable) {
      return `Refused before signing: mandate ${id} can pay at most ${spendable} right now (requested ${value} + fee ${fee}).`;
    }
    const chainId = await publicClient.getChainId();
    const { receipt, hash } = makeReceipt({
      mandate: `eip155:${chainId}:${config.vault}/${id}`,
      request: input.url ? { url: input.url } : undefined,
      purpose: input.purpose,
      quote: { amount: value.toString(), asset: m.asset },
    });
    const auth: SpendAuthorization = {
      mandateId: id,
      recipient: input.recipient as Address,
      amount: value,
      receipt: hash,
      fee,
      nonce: Mandates.randomNonce(),
      deadline: BigInt(Math.floor(Date.now() / 1000) + 600),
    };
    const agentWallet = createWalletClient({ transport: http(config.rpc), account: agent });
    const signature = await mandates.sign(agentWallet, auth);
    return { auth, signature, receipt };
  }

  const server = new McpServer({ name: "creditchain-agents", version: "0.1.0" });

  const field = z.string().min(1).max(256);
  const amountWei = z.string().regex(/^(0|[1-9][0-9]{0,77})$/);
  const count = z.number().int().nonnegative().safe();
  const labels = z.array(field).max(32);
  server.registerTool("agent_passport_inspect", {
    title: "Inspect a pinned economic identity",
    description: "Verify signed lifecycle continuity. The caller must supply the trusted latest tip. No spending authority.",
    annotations: { readOnlyHint: true, openWorldHint: false },
    inputSchema: { anchor: field, tip: field, history: z.array(z.record(z.string(), z.unknown())).min(1).max(4096) },
  }, async ({history, anchor, tip}) => json(inspectAgent(history as unknown as PassportEvent[], anchor, tip)));
  server.registerTool("session_account_inspect", {
    title: "Reconcile session movements",
    description: "Account for transfers, remaining principal and credit liabilities. Verify on-chain evidence separately.",
    annotations: { readOnlyHint: true, openWorldHint: false },
    inputSchema: {
      session: field, fundedWei: amountWei, lockedWei: amountWei, buyerReturnedWei: amountWei, buyerClaimWei: amountWei,
      orders: z.array(z.object({order:field, paidProviderWei:amountWei, paidSupplierWei:amountWei,
        claimProviderWei:amountWei, claimSupplierWei:amountWei}).strict()).min(1).max(16),
    },
  }, async (account) => json(inspectSession(account)));
  server.registerTool("funded_right_inspect", {
    title: "Reconcile one funded claim",
    description: "Check a supplied v1 accounting snapshot. Independently authenticate finality, ownership and legal eligibility.",
    annotations: { readOnlyHint: true, openWorldHint: false },
    inputSchema: {
      id:field, enterprise:address, buyer:address, holder:address,
      faceWei:amountWei, laterWei:amountWei, fundedWei:amountWei, remainingWei:amountWei, saleWei:amountWei,
      firstAccepted:z.boolean(), laterAccepted:z.boolean(), transferable:z.boolean(),
      disputed:z.boolean(), collected:z.boolean(), returned:z.boolean(), maturity:count, asOf:count,
    },
  }, async (position) => json(inspectFundedRight(position)));
  server.registerTool("capital_allocation_inspect", {
    title: "Reconcile allocated principal and holder",
    description: "Read-only accounting of one supplied CapitalRight snapshot. Verify the chain, finality and account balances separately.",
    annotations: { readOnlyHint: true, openWorldHint: false },
    inputSchema: {
      id:field, enterprise:address, holder:address, provider:address, buyer:address,
      faceWei:amountWei, advanceWei:amountWei, cashWei:amountWei, reserveWei:amountWei,
      otherReservedWei:amountWei, financingCostWei:amountWei, networkWei:amountWei,
      fundedAt:count, assignedAt:count, collectedAt:count, maturity:count, asOf:count, cutoff:count, revoked:z.boolean(),
    },
  }, async (position) => json(inspectPortfolioRight(position)));
  server.registerTool("custody_review", {
    title: "Verify a captured planning receipt",
    description: "Offline inspection only. Obtain the header root and exact checkpoint separately. No payment, signing, drawing access or live authority.",
    annotations: { readOnlyHint: true, openWorldHint: false },
    inputSchema: {
      record: z.string().min(1).max(200000),
      root: z.string().regex(/^[a-f0-9]{64}$/),
      checkpoint: z.string().regex(/^[a-f0-9]{64}$/),
      seq: z.number().int().min(1).max(96),
    },
  }, async ({ record, ...pin }) => {
    try { return json(await readCustody(record, pin)); }
    catch { return { isError: true, content: [{ type: "text" as const, text: "Unverified planning record" }] }; }
  });
  server.registerTool("continuity_review", {
    title: "Inspect an operator change in the planning rehearsal",
    description: "Read-only outstanding claim and spending-cap arithmetic. No finality, signing or payment authority.",
    annotations: {readOnlyHint: true, openWorldHint: false},
    inputSchema: {
      disposition: z.enum(["pending", "completed", "refunded", "awarded", "winding-down"]),
      reviewer: amountWei, engineer: amountWei, buyer: amountWei, fulfiller: amountWei,
      escrow: amountWei, spent: amountWei, pending: amountWei, held: amountWei,
    },
  }, async terms => json(continuityPreview(terms)));
  server.registerTool("industrial_savings_review", {
    title: "Compare verified layout costs against the licensed fallback",
    description: "Read-only synthetic whole-unit arithmetic. Independently verify the inputs, rights, loss limits and liquidity before requesting a mandate.",
    annotations: { readOnlyHint: true, openWorldHint: false },
    inputSchema: {
      fallback: amountWei, proposed: amountWei, acquisition: amountWei, production: amountWei,
      reviewPay: amountWei, reviewCost: amountWei, relayPay: amountWei, relayCost: amountWei,
      mandate: amountWei, price: amountWei, shareBps: amountWei, route: z.enum(["direct", "shared"]),
      pricing: z.enum(["fixed", "share"]),
    },
  }, async (terms) => json(industrialPreview(terms)));
  server.registerTool("supply_budget_review", {
    title: "Compare a synthetic supply offer with the customer's alternative",
    description: "Read-only exposure and reserve arithmetic. All values must use the same unit. No payment or signing.",
    annotations: { readOnlyHint: true, openWorldHint: false },
    inputSchema: {
      value: amountWei, alternative: amountWei, handling: amountWei, price: amountWei,
      fees: amountWei, committed: amountWei, maximum: amountWei, reserve: amountWei, cash: amountWei,
    },
  }, async (terms) => json(supplyPreview(terms)));
  server.registerTool("industry_order_preview", {
    title: "Check a voluntary engineering order",
    description: "Compare projected customer, seller and financier benefits in common units. Read only, with no signing or settlement authority.",
    annotations: { readOnlyHint: true, openWorldHint: false },
    inputSchema: {
      face:amountWei, advance:amountWei, enterpriseCost:amountWei, financingCost:amountWei,
      value:amountWei, alternative:amountWei, price:amountWei, financed:z.boolean(),
    },
  }, async (terms) => json(previewIndustryOrder(terms)));
  const serviceSchema = {
    policy: z.object({
      chainId:count,genesis:field,contract:address,buyer:address,mandate:field,workflow:field,
      providers:z.array(address).max(32),suppliers:z.array(address).max(32),
      principalCap:amountWei,grossCap:amountWei,feeCap:amountWei,
      shared:z.boolean(),revision:count,deadline:count,
    }).strict(),
    offers:z.array(z.object({
      quote:z.object({
        id:field,stage:field,provider:address,supplier:address,reserve:amountWei,price:amountWei,
        share:amountWei,expiry:count,lease:field,outputSpec:field,revision:count,
        validUntil:count,slot:field,observed:count,
      }).strict(),signature:field,
    }).strict()).max(32),
  };
  server.registerTool(
    "service_offer_preview",
    {
      title: "Review signed service offers",
      description: "Check service/1 signatures, mandate scope, timing and per-offer ceilings. Does not reserve capacity or funds.",
      annotations: { readOnlyHint: true, openWorldHint: false },
      inputSchema: serviceSchema,
    },
    async ({policy,offers}) => json(await previewService(policy,offers,Math.floor(Date.now()/1000))),
  );
  server.registerTool(
    "queue_offer_preview",
    {
      title: "Compare offers to the buyer's pinned build queue",
      description: "Check signed terms and the buyer's output commitment. No job data, authorization, reservation or aggregate budget check.",
      annotations: { readOnlyHint: true, openWorldHint: false },
      inputSchema: { ...serviceSchema, expectedSpec: z.string().regex(/^0x[0-9a-fA-F]{64}$/) },
    },
    async ({policy,offers,expectedSpec}) => json(await previewQueue(policy,offers,Math.floor(Date.now()/1000),expectedSpec)),
  );
  server.registerTool(
    "compute_offer_preview",
    {
      title: "Review signed build offers",
      description: "Compare exact compiler commitments against local policy. No source upload, hold or signing.",
      annotations: { readOnlyHint: true, openWorldHint: false },
      inputSchema: {
        policy: z.object({
          order:field,chainId:count,contract:field,buyer:field,providers:labels,suppliers:labels,
          disclosure:z.enum(["local","shared"]),revision:count,priceLimit:amountWei,gasLimit:amountWei,
          deadline:count,maxAgeMs:count,
        }).strict(),
        bids: z.array(z.object({
          terms:z.object({
            order:field,buyer:field,provider:field,supplier:field,quoteId:field,quoteRevision:count,
            priceWei:amountWei,supplierWei:amountWei,gasWei:amountWei,observed:count,free:count,
            queue:count,etaMs:count,expires:count,leaseUntil:count,resource:field,failure:field,
          }).strict(),signature:field,
        }).strict()).max(32),
      },
    },
    async ({policy,bids}) => json(await previewBuild(policy,bids,Date.now())),
  );
  server.registerTool(
    "procurement_preview",
    {
      title: "Preview procurement alternatives",
      description: "Compare bounded offers locally. This advisory result cannot reserve funds, authorize a payment or sign a transaction.",
      annotations: { readOnlyHint: true, openWorldHint: false },
      inputSchema: {
        job: z.object({
          id: field, deployment: field, work: field, input: field, settings: field,
          dependencies: field, schema: field, evidence: field, scope: field,
          privacy: z.enum(["local", "shared"]), providers: labels, tools: labels,
          reward: count.positive(), deadlineMs: count.positive(), maximumWei: amountWei,
          gasWei: amountWei, failureTerms: field,
        }).strict(),
        offers: z.array(z.object({
          route: z.enum(["direct", "reuse", "market", "delegate"]), provider: field, tools: labels,
          available: z.boolean(), latencyMs: count, successBps: count.max(10000),
          resourceCost: count, feeWei: amountWei, gasWei: amountWei,
        }).strict()).max(32),
        reservedWei: amountWei,
        elapsedMs: count,
      },
    },
    async ({ job, offers, reservedWei, elapsedMs }) =>
      json(planPurchase(job, offers, "router", reservedWei, elapsedMs)),
  );

  server.registerTool(
    "contracts",
    {
      title: "Contract addresses",
      description:
        "Addresses of the ERC-AGM v2 mandate vault, the quantum escape registry, and the canonical x402, Permit2, ERC-4337 and ERC-8004 contracts. Each has the same address on every EVM chain that has it.",
      inputSchema: {},
      annotations: { readOnlyHint: true },
    },
    async () => json({ rpc: config.rpc, chainId: await publicClient.getChainId(), vault: config.vault, standards, canonical, mlDsaPrecompiles }),
  );

  server.registerTool(
    "mandate_status",
    {
      title: "Mandate status",
      description:
        "Everything about one spending mandate: owner, agent, asset, limits, what has been spent, what can be spent right now, and the owner's worst case in one sentence.",
      inputSchema: { mandateId: amount },
      annotations: { readOnlyHint: true },
    },
    async ({ mandateId }) => {
      const id = BigInt(mandateId);
      const m = await mandates.get(id);
      if (m.owner === "0x0000000000000000000000000000000000000000") return refuse(`Mandate ${id} does not exist.`);
      return json({ mandateId: id, ...m, spendableNow: await mandates.spendableNow(id), worstCase: Mandates.worstCase(m), thisServerIsTheAgent: agent ? m.agent.toLowerCase() === agent.address.toLowerCase() : false });
    },
  );

  server.registerTool(
    "mandate_pay",
    {
      title: "Pay from a mandate",
      description:
        "Pay `amount` (smallest unit of the mandate's asset) to `recipient` from mandate `mandateId`, with a receipt recording what it was for. The chain enforces the owner's limits; a payment outside them is refused and moves nothing. With a relayer configured, the agent pays no gas.",
      inputSchema: {
        mandateId: amount,
        recipient: address,
        amount,
        purpose: z.string().max(200).optional().describe("what this payment buys, recorded in the receipt"),
        url: z.string().url().optional().describe("the paid-for request, recorded in the receipt"),
      },
      annotations: { destructiveHint: false, openWorldHint: true },
    },
    async (input) => {
      const result = await authorize(input);
      if (typeof result === "string") return refuse(result);
      const { auth, signature, receipt } = result;
      const sender = relayer ?? agent!;
      const wallet = createWalletClient({ transport: http(config.rpc), account: sender });
      const hash = relayer
        ? await mandates.relay(wallet, auth, signature)
        : await mandates.spend(wallet, auth.mandateId, auth.recipient, auth.amount, auth.receipt);
      const mined = await publicClient.waitForTransactionReceipt({ hash });
      return json({ transaction: hash, status: mined.status, relayed: Boolean(relayer), fee: auth.fee, receiptHash: auth.receipt, receipt, keepThisReceipt: "The chain stores only the hash; keep the document to prove what this payment bought." });
    },
  );

  server.registerTool(
    "mandate_sign",
    {
      title: "Sign a payment for someone else to submit",
      description:
        "Like mandate_pay, but returns the signed authorization instead of sending it, for an external relayer or facilitator. Valid for 10 minutes; usable once.",
      inputSchema: { mandateId: amount, recipient: address, amount, purpose: z.string().max(200).optional(), url: z.string().url().optional() },
      annotations: { readOnlyHint: true },
    },
    async (input) => {
      const result = await authorize(input);
      if (typeof result === "string") return refuse(result);
      return json({ vault: config.vault, authorization: result.auth, signature: result.signature, receipt: result.receipt });
    },
  );

  server.registerTool(
    "receipt_hash",
    {
      title: "Receipt hash",
      description: "The 32-byte commitment of a receipt document: keccak256 of its RFC 8785 canonical JSON.",
      inputSchema: { document: z.record(z.string(), z.unknown()) },
      annotations: { readOnlyHint: true },
    },
    async ({ document }) => json({ canonical: canonicalJson(document), hash: receiptHash(document as Receipt) }),
  );

  server.registerTool(
    "escape_status",
    {
      title: "Post-quantum escape key",
      description:
        "Whether an account has registered a post-quantum escape key (and which scheme and recovery address), and whether this chain can verify ML-DSA signatures natively (EIP-8355).",
      inputSchema: { account: address },
      annotations: { readOnlyHint: true },
    },
    async ({ account }) => {
      const e = await escape.of(account as Address);
      return json({ account, registered: e.scheme !== 0, ...e, chainHasMlDsaPrecompiles: await escape.hasMlDsa(65) });
    },
  );

  return server;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const server = createServer(configFromEnv());
  await server.connect(new StdioServerTransport());
}

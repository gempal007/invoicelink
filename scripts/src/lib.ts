/**
 * Shared helpers for the InvoiceLink scripts.
 *
 * Adapted from the Aevum Starter Kit's `@aevum-kit/aevum` package (MIT, PQA Labs):
 * chain definitions, the tUSD8 EIP-712 domain, EIP-3009 typed data, and the
 * chunked eth_getLogs reader (Aevum rejects ranges over 1,000 blocks).
 * The InvoiceCheckout ABI here is InvoiceLink's own.
 */
import {
  createPublicClient,
  defineChain,
  getAbiItem,
  http,
  isAddress,
  isHex,
  keccak256,
  parseAbi,
  toHex,
  type AbiEvent,
  type Address,
  type GetLogsReturnType,
  type Hex,
  type PublicClient,
} from "viem";

/** QDay Aevum testnet. */
export const aevumTestnet = defineChain({
  id: 44005,
  name: "QDay Aevum Testnet",
  nativeCurrency: { name: "Test QDAY", symbol: "tQDAY", decimals: 18 },
  rpcUrls: { default: { http: ["https://rpc-test.qday.info"] } },
  blockExplorers: { default: { name: "Aevum Explorer", url: "https://explorer-test.qday.info" } },
  contracts: { multicall3: { address: "0xcA11bde05977b3631167028862bE2a173976CA11" } },
  testnet: true,
});

/** Local anvil. Start with `anvil --hardfork shanghai` (chain 31337). */
export const localAnvil = defineChain({
  id: 31337,
  name: "Local (anvil)",
  nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
  rpcUrls: { default: { http: ["http://127.0.0.1:8545"] } },
  testnet: true,
});

/** `anvil --fork-url https://rpc-test.qday.info --chain-id 440050 --port 8555`. */
export const AEVUM_FORK_CHAIN_ID = 440050;
export const aevumFork = defineChain({
  ...aevumTestnet,
  id: AEVUM_FORK_CHAIN_ID,
  name: "Aevum fork (local)",
  rpcUrls: { default: { http: ["http://127.0.0.1:8555"] } },
  blockExplorers: undefined,
});

/** Largest block range a single eth_getLogs call may cover on Aevum. */
export const MAX_LOG_RANGE = 1000n;

export const TUSD8_ADDRESS: Address = "0x456569838f1d43009A91ebA4263147Afd7233483";
export const TUSD8_DECIMALS = 6;

export const EXPLORER = "https://explorer-test.qday.info";
export const txUrl = (hash: string) => `${EXPLORER}/tx/${hash}`;
export const addressUrl = (address: string) => `${EXPLORER}/address/${address}`;

/** ABI of contracts/src/InvoiceCheckout.sol. */
export const invoiceCheckoutAbi = parseAbi([
  "function token() view returns (address)",
  "function createInvoice(bytes32 invoiceId, uint256 amount, uint64 expiresAt)",
  "function pay(bytes32 invoiceId)",
  "function payWithAuthorization(bytes32 invoiceId, address from, uint256 validAfter, uint256 validBefore, uint8 v, bytes32 r, bytes32 s)",
  "function authorizationNonce(bytes32 invoiceId) view returns (bytes32)",
  "function invoiceOf(bytes32 invoiceId) view returns ((address merchant, uint256 amount, uint64 expiresAt, bool exists))",
  "function paymentOf(bytes32 invoiceId) view returns ((address payer, uint64 paidAt, uint256 amount))",
  "function isPaid(bytes32 invoiceId) view returns (bool)",
  "event InvoiceCreated(bytes32 indexed invoiceId, address indexed merchant, uint256 amount, uint64 expiresAt)",
  "event InvoicePaid(bytes32 indexed invoiceId, address indexed payer, uint256 amount)",
  "error InvoiceExists(bytes32 invoiceId)",
  "error InvoiceNotFound(bytes32 invoiceId)",
  "error AlreadyPaid(bytes32 invoiceId)",
  "error InvoiceExpired(bytes32 invoiceId)",
  "error ZeroAmount()",
  "error ZeroAddress()",
  "error InvalidExpiry()",
]);

export const erc20Abi = parseAbi([
  "function name() view returns (string)",
  "function symbol() view returns (string)",
  "function decimals() view returns (uint8)",
  "function balanceOf(address) view returns (uint256)",
  "function allowance(address owner, address spender) view returns (uint256)",
  "function approve(address spender, uint256 amount) returns (bool)",
  "function transfer(address to, uint256 amount) returns (bool)",
  "event Transfer(address indexed from, address indexed to, uint256 value)",
]);

/** EIP-712 domain of tUSD8. MockUSD8 (local) uses the same name and version. */
export function tusd8Domain(chainId: number, verifyingContract: Address) {
  return { name: "tUSD8", version: "2", chainId, verifyingContract } as const;
}

export const receiveWithAuthorizationTypes = {
  ReceiveWithAuthorization: [
    { name: "from", type: "address" },
    { name: "to", type: "address" },
    { name: "value", type: "uint256" },
    { name: "validAfter", type: "uint256" },
    { name: "validBefore", type: "uint256" },
    { name: "nonce", type: "bytes32" },
  ],
} as const;

export interface CheckoutAuthorization {
  from: Address;
  /** Must be the InvoiceCheckout contract. */
  to: Address;
  value: bigint;
  validAfter: bigint;
  validBefore: bigint;
  /** Must be `InvoiceCheckout.authorizationNonce(invoiceId)`. */
  nonce: Hex;
}

/** Typed data for `signTypedData` (viem / wagmi). Pass the result straight to the wallet. */
export function checkoutTypedData(chainId: number, token: Address, message: CheckoutAuthorization) {
  return {
    domain: tusd8Domain(chainId, token),
    types: receiveWithAuthorizationTypes,
    primaryType: "ReceiveWithAuthorization" as const,
    message,
  };
}

/** A signature window that is valid at once (validAfter = 0) and lasts `seconds`. */
export function authorizationWindow(seconds = 600, nowMs = Date.now()) {
  const now = BigInt(Math.floor(nowMs / 1000));
  return { validAfter: 0n, validBefore: now + BigInt(seconds) };
}

/** eth_getLogs over any range, split into ≤1,000-block requests (Aevum's limit). */
export async function getLogsChunked<E extends AbiEvent>(
  client: PublicClient,
  { address, event, args, fromBlock, toBlock, step = MAX_LOG_RANGE, onProgress }: {
    address: Address;
    event: E;
    args?: Record<string, unknown>;
    fromBlock: bigint;
    toBlock?: bigint;
    step?: bigint;
    onProgress?: (done: bigint, total: bigint) => void;
  },
): Promise<GetLogsReturnType<E>> {
  if (step < 1n || step > MAX_LOG_RANGE) throw new Error(`step must be between 1 and ${MAX_LOG_RANGE}`);
  const end = toBlock ?? (await client.getBlockNumber());
  const total = end >= fromBlock ? end - fromBlock + 1n : 0n;
  const out: unknown[] = [];
  for (let start = fromBlock; start <= end; start += step) {
    const stop = start + step - 1n > end ? end : start + step - 1n;
    // eslint-disable-next-line @typescript-eslint/no-explicit-any
    const logs = await client.getLogs({ address, event, args, fromBlock: start, toBlock: stop } as any);
    out.push(...logs);
    onProgress?.(stop - fromBlock + 1n, total);
  }
  return out as GetLogsReturnType<E>;
}

// ---------- env ----------

export function required(name: string): string {
  const v = process.env[name]?.trim();
  if (!v) {
    console.error(`Missing ${name}. Copy scripts/.env.example to scripts/.env and fill it in.`);
    process.exit(1);
  }
  return v;
}

export function requiredAddress(name: string): Address {
  const v = required(name);
  if (!isAddress(v)) {
    console.error(`${name} is not a valid address: ${v}`);
    process.exit(1);
  }
  return v;
}

export function requiredKey(name: string): Hex {
  const v = required(name);
  const key = (v.startsWith("0x") ? v : `0x${v}`) as Hex;
  if (!isHex(key) || key.length !== 66) {
    console.error(`${name} must be a 32-byte hex private key.`);
    process.exit(1);
  }
  return key;
}

/** Picks the chain from the RPC's chain ID: Aevum testnet, `make fork`, or plain anvil. */
export async function connect() {
  const rpcUrl = process.env.RPC_URL?.trim() || aevumTestnet.rpcUrls.default.http[0];
  const probe = createPublicClient({ transport: http(rpcUrl) });
  const id = await probe.getChainId();
  const chain = id === aevumTestnet.id ? aevumTestnet : id === aevumFork.id ? aevumFork : { ...localAnvil, id };
  const client = createPublicClient({ chain, transport: http(rpcUrl) });
  return { client, chain, rpcUrl };
}

/** Invoice id from an env var (raw bytes32 hex) or a human label (hashed). */
export function invoiceIdFromEnv(): Hex {
  const raw = process.env.INVOICE_ID?.trim();
  if (raw) {
    if (!isHex(raw) || raw.length !== 66) {
      console.error("INVOICE_ID must be a 32-byte hex value (0x + 64 hex chars).");
      process.exit(1);
    }
    return raw;
  }
  const label = process.env.INVOICE_LABEL?.trim() || `inv-${Date.now()}`;
  return keccak256(toHex(label));
}

export function invoicePaidEvent() {
  return getAbiItem({ abi: invoiceCheckoutAbi, name: "InvoicePaid" });
}

export function invoiceCreatedEvent() {
  return getAbiItem({ abi: invoiceCheckoutAbi, name: "InvoiceCreated" });
}

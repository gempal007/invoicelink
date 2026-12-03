/**
 * Gasless payment, end to end, the way a real app does it:
 *   1. BUYER signs an EIP-3009 ReceiveWithAuthorization (off-chain, free).
 *      The signature authorizes exactly the invoice's on-chain amount, and the
 *      nonce ties it to this invoice — it cannot pay a different invoice or
 *      a different amount.
 *   2. RELAYER (merchant backend) submits InvoiceCheckout.payWithAuthorization
 *      and pays the gas. The signature window is capped at the invoice expiry.
 *
 *   INVOICE_ID=0x… pnpm pay-gasless
 *
 * Env (scripts/.env): RPC_URL, CHECKOUT_ADDRESS, BUYER_KEY, RELAYER_KEY.
 */
import { createWalletClient, formatUnits, http, parseSignature } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import {
  authorizationWindow,
  checkoutTypedData,
  connect,
  erc20Abi,
  invoiceCheckoutAbi,
  invoiceIdFromEnv,
  requiredAddress,
  requiredKey,
  txUrl,
} from "./lib.js";

const { client, chain, rpcUrl } = await connect();
const checkout = requiredAddress("CHECKOUT_ADDRESS");
const buyer = privateKeyToAccount(requiredKey("BUYER_KEY"));
const relayer = createWalletClient({ account: privateKeyToAccount(requiredKey("RELAYER_KEY")), chain, transport: http(rpcUrl) });

const invoiceId = invoiceIdFromEnv();
const invoice = await client.readContract({
  address: checkout,
  abi: invoiceCheckoutAbi,
  functionName: "invoiceOf",
  args: [invoiceId],
});
if (!invoice.exists) {
  console.error(`Invoice ${invoiceId} does not exist.`);
  process.exit(1);
}
if (await client.readContract({ address: checkout, abi: invoiceCheckoutAbi, functionName: "isPaid", args: [invoiceId] })) {
  console.error(`Invoice ${invoiceId} is already paid.`);
  process.exit(1);
}

const token = await client.readContract({ address: checkout, abi: invoiceCheckoutAbi, functionName: "token" });
const decimals = await client.readContract({ address: token, abi: erc20Abi, functionName: "decimals" });

// 1. Buyer signs. The nonce ties the signature to this invoice.
const nonce = await client.readContract({ address: checkout, abi: invoiceCheckoutAbi, functionName: "authorizationNonce", args: [invoiceId] });
const { validAfter, validBefore: windowEnd } = authorizationWindow(600);
// Never let the signature outlive the invoice itself.
const validBefore = windowEnd < invoice.expiresAt ? windowEnd : invoice.expiresAt;
const signature = await buyer.signTypedData(
  checkoutTypedData(chain.id, token, { from: buyer.address, to: checkout, value: invoice.amount, validAfter, validBefore, nonce }),
);
const { v, r, s, yParity } = parseSignature(signature);
console.log(`Buyer ${buyer.address} signed ${formatUnits(invoice.amount, decimals)} tUSD8 for invoice ${invoiceId}`);
console.log(`  signature valid until ${new Date(Number(validBefore) * 1000).toISOString()}`);

// 2. Relayer submits. Simulate first so a bad signature fails here, not on chain.
const call = {
  account: relayer.account,
  address: checkout,
  abi: invoiceCheckoutAbi,
  functionName: "payWithAuthorization",
  args: [invoiceId, buyer.address, validAfter, validBefore, v !== undefined ? Number(v) : 27 + (yParity ?? 0), r, s],
} as const;
await client.simulateContract(call);
const hash = await relayer.writeContract({ ...call, type: "legacy" });
const receipt = await client.waitForTransactionReceipt({ hash });

console.log(`Relayer ${relayer.account.address} submitted: ${receipt.status} in block ${receipt.blockNumber}`);
console.log(chain.id === 44005 ? txUrl(hash) : `tx ${hash}`);

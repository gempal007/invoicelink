/**
 * Buyer pays an invoice the standard way: approve the exact on-chain amount,
 * then call pay(). The contract enforces the amount and the expiry — the buyer
 * cannot underpay and cannot pay an expired invoice.
 *
 *   INVOICE_ID=0x… pnpm pay
 *
 * Env (scripts/.env): RPC_URL, CHECKOUT_ADDRESS, BUYER_KEY.
 */
import { formatUnits } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { createWalletClient, http } from "viem";
import {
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
const wallet = createWalletClient({ account: buyer, chain, transport: http(rpcUrl) });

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
if (BigInt(Math.floor(Date.now() / 1000)) >= invoice.expiresAt) {
  console.error(`Invoice ${invoiceId} expired at ${new Date(Number(invoice.expiresAt) * 1000).toISOString()}.`);
  process.exit(1);
}

const token = await client.readContract({ address: checkout, abi: invoiceCheckoutAbi, functionName: "token" });
const decimals = await client.readContract({ address: token, abi: erc20Abi, functionName: "decimals" });
console.log(`Paying invoice ${invoiceId}: ${formatUnits(invoice.amount, decimals)} tUSD8 to ${invoice.merchant}`);

// 1. Approve the exact invoice amount.
const approveHash = await wallet.writeContract({
  account: buyer,
  address: token,
  abi: erc20Abi,
  functionName: "approve",
  args: [checkout, invoice.amount],
  type: "legacy",
});
await client.waitForTransactionReceipt({ hash: approveHash });
console.log(`Approved: ${chain.id === 44005 ? txUrl(approveHash) : approveHash}`);

// 2. Pay. Simulate first so a bad state fails here, not on chain.
const call = {
  account: buyer,
  address: checkout,
  abi: invoiceCheckoutAbi,
  functionName: "pay",
  args: [invoiceId],
} as const;
await client.simulateContract(call);
const hash = await wallet.writeContract({ ...call, type: "legacy" });
const receipt = await client.waitForTransactionReceipt({ hash });

console.log(`Paid: ${receipt.status} in block ${receipt.blockNumber}`);
console.log(chain.id === 44005 ? txUrl(hash) : `tx ${hash}`);

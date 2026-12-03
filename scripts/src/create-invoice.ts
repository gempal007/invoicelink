/**
 * Merchant creates an invoice: amount + expiry are written on-chain, so the
 * contract — not the app — enforces "pay exactly this much, before this time".
 *
 *   INVOICE_LABEL=inv-2026-12-01 AMOUNT=12.50 EXPIRES_IN=3600 pnpm create-invoice
 *   INVOICE_ID=0x… AMOUNT=12.50 pnpm create-invoice   # reuse a fixed id
 *
 * Env (scripts/.env): RPC_URL, CHECKOUT_ADDRESS, MERCHANT_KEY.
 * AMOUNT is in tUSD8 (6 decimals). EXPIRES_IN is seconds from now (default 3600).
 */
import { formatUnits, parseUnits } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { createWalletClient, http } from "viem";
import { connect, invoiceCheckoutAbi, invoiceIdFromEnv, requiredAddress, requiredKey, txUrl } from "./lib.js";

const { client, chain, rpcUrl } = await connect();
const checkout = requiredAddress("CHECKOUT_ADDRESS");
const merchant = privateKeyToAccount(requiredKey("MERCHANT_KEY"));
const wallet = createWalletClient({ account: merchant, chain, transport: http(rpcUrl) });

const invoiceId = invoiceIdFromEnv();
const amount = parseUnits(process.env.AMOUNT ?? "5", 6);
const expiresIn = BigInt(process.env.EXPIRES_IN ?? "3600");
const expiresAt = BigInt(Math.floor(Date.now() / 1000)) + expiresIn;

const existing = await client.readContract({
  address: checkout,
  abi: invoiceCheckoutAbi,
  functionName: "invoiceOf",
  args: [invoiceId],
});
if (existing.exists) {
  console.error(`Invoice ${invoiceId} already exists (merchant ${existing.merchant}, ${formatUnits(existing.amount, 6)} tUSD8).`);
  process.exit(1);
}

const call = {
  account: merchant,
  address: checkout,
  abi: invoiceCheckoutAbi,
  functionName: "createInvoice",
  args: [invoiceId, amount, expiresAt],
} as const;
await client.simulateContract(call);
const hash = await wallet.writeContract({ ...call, type: "legacy" });
const receipt = await client.waitForTransactionReceipt({ hash });

console.log(`Invoice ${invoiceId}`);
console.log(`  merchant : ${merchant.address}`);
console.log(`  amount   : ${formatUnits(amount, 6)} tUSD8`);
console.log(`  expires  : ${new Date(Number(expiresAt) * 1000).toISOString()} (in ${expiresIn}s)`);
console.log(`  status   : ${receipt.status} in block ${receipt.blockNumber}`);
console.log(chain.id === 44005 ? txUrl(hash) : `tx ${hash}`);

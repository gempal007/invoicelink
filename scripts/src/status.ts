/**
 * Reads an invoice's on-chain state, and optionally scans InvoicePaid receipts.
 *
 *   INVOICE_ID=0x… pnpm status            # one invoice: terms + payment (if any)
 *   pnpm status                            # recent InvoicePaid events (last 5,000 blocks)
 *   FROM_BLOCK=2970000 pnpm status
 *   ADDRESS=0x… pnpm status                # only payments from this payer
 */
import { formatUnits, isAddress, type Address } from "viem";
import {
  connect,
  erc20Abi,
  getLogsChunked,
  invoiceCheckoutAbi,
  invoiceIdFromEnv,
  invoicePaidEvent,
  requiredAddress,
} from "./lib.js";

const { client } = await connect();
const checkout = requiredAddress("CHECKOUT_ADDRESS");
const payer = process.env.ADDRESS && isAddress(process.env.ADDRESS) ? (process.env.ADDRESS as Address) : undefined;
const head = await client.getBlockNumber();
const fromBlock = process.env.FROM_BLOCK ? BigInt(process.env.FROM_BLOCK) : head > 5000n ? head - 5000n : 0n;

const token = await client.readContract({ address: checkout, abi: invoiceCheckoutAbi, functionName: "token" });
const decimals = await client.readContract({ address: token, abi: erc20Abi, functionName: "decimals" });

if (process.env.INVOICE_ID) {
  const invoiceId = invoiceIdFromEnv();
  const invoice = await client.readContract({
    address: checkout,
    abi: invoiceCheckoutAbi,
    functionName: "invoiceOf",
    args: [invoiceId],
  });
  if (!invoice.exists) {
    console.log(`Invoice ${invoiceId} does not exist.`);
    process.exit(0);
  }
  const payment = await client.readContract({
    address: checkout,
    abi: invoiceCheckoutAbi,
    functionName: "paymentOf",
    args: [invoiceId],
  });
  console.log(`Invoice ${invoiceId}`);
  console.log(`  merchant : ${invoice.merchant}`);
  console.log(`  amount   : ${formatUnits(invoice.amount, decimals)} tUSD8`);
  console.log(`  expires  : ${new Date(Number(invoice.expiresAt) * 1000).toISOString()}`);
  if (payment.payer === "0x0000000000000000000000000000000000000000") {
    console.log(`  status   : UNPAID`);
  } else {
    console.log(`  status   : PAID by ${payment.payer} at ${new Date(Number(payment.paidAt) * 1000).toISOString()}`);
  }
  process.exit(0);
}

const logs = await getLogsChunked(client, {
  address: checkout,
  event: invoicePaidEvent(),
  args: payer ? { payer } : undefined,
  fromBlock,
  toBlock: head,
  onProgress: (done: bigint, total: bigint) => process.stderr.write(`\rscanned ${done}/${total} blocks`),
});
process.stderr.write("\n");

for (const log of logs) {
  console.log(`block ${log.blockNumber}  invoice ${log.args.invoiceId}  payer ${log.args.payer}  ${formatUnits(log.args.amount ?? 0n, decimals)} tUSD8`);
}
console.log(`${logs.length} payment(s) between blocks ${fromBlock} and ${head}.`);

# InvoiceLink

Invoice checkout tUSD8 di Aevum testnet (QDay Builder Challenge #1, track
Invoice Payments). Dibangun dari Aevum Starter Kit (MIT, PQA Labs).

## Masalah yang diselesaikan

Checkout contoh starter kit membiarkan **siapa pun menandai order lunas
dengan jumlah berapa pun** (`pay(orderId, 1)` melunasi order seharga
0,000001 tUSD8) — jumlah hanya "ditebak" aplikasi. InvoiceLink menulis
**jumlah + expiry invoice on-chain oleh merchant** saat invoice dibuat, dan
kontrak yang menegakkannya:

- `pay(invoiceId)` — bayar jumlah invoice persis (approve + call).
- `payWithAuthorization(invoiceId, ...)` — gasless via EIP-3009; nonce
  terikat invoiceId, jadi tanda tangan tak bisa dipakai ulang untuk invoice
  lain atau jumlah lain.
- Invoice kedaluwarsa tidak bisa dibayar; invoice yang sama tidak bisa
  dibayar dua kali; kontrak tidak pernah memegang dana (buyer → merchant
  langsung). Event `InvoicePaid` = kuitansi terverifikasi.

## Status

- **Fase build 1 (lokal) SELESAI 27 Nov 2026.**
- **Fase deploy testnet SELESAI 3 Des 2026 — kontrak live di Aevum testnet,
  alur pembayaran end-to-end terverifikasi on-chain (lihat
  [DEPLOY-2026-12-03.md](DEPLOY-2026-12-03.md)).**
- Kontrak: `contracts/src/InvoiceCheckout.sol` (Shanghai, solc 0.8.24).
- **InvoiceCheckout (Aevum testnet, chain 44005):
  `0xF34b15038D3235BA70E2Da10697E1BFAc4eA2da0`**
  — [explorer](https://explorer-test.qday.info/address/0xF34b15038D3235BA70E2Da10697E1BFAc4eA2da0)
- Deploy tx:
  [`0x5fb2292a7ea05f02ce7f5721afc4289b57409d992a03fd616f1f3ca512edfc02`](https://explorer-test.qday.info/tx/0x5fb2292a7ea05f02ce7f5721afc4289b57409d992a03fd616f1f3ca512edfc02)
  (blok 4733250, 3 Des 2026).
- Test wallet (merchant/relayer/deployer, publik):
  `0x69fa8A3B05613381Cec7F3C9F74dfBd232Ba783B`
  — buyer demo terpisah:
  `0x21dBD2e2F2F67eF5eB8420Be7e0D823CAe6Dc7d7`
  (lihat `wallet/README.md`).
- Alamat kontrak testnet: **0xF34b15038D3235BA70E2Da10697E1BFAc4eA2da0**.

## Hasil test (27 Nov 2026)

| Suite | Hasil |
|---|---|
| Unit (`forge test`, MockUSD8) | **22/22 PASS** (termasuk 2 fuzz, 256 runs tiap satu) |
| Fork vs tUSD8 asli (`--fork-url aevum`) | **4/4 PASS** (domain EIP-712, pay standar, pay gasless, invoice kedaluwarsa) |
| Bytecode Shanghai-safe | **4/4 blobs lulus** (`tools/check-shanghai.mjs` kit) |
| Skrip viem di fork lokal | **E2E lulus**: create 12,5 → pay → status PAID; create 7,25 → pay-gasless → status PAID; scan event menemukan 2 pembayaran |
| Typecheck skrip (`tsc --noEmit`) | lulus |

## Reproduksi

```bash
cd contracts
forge install    # forge-std + OpenZeppelin (lib/ tidak di-commit)
forge build
forge test                                  # unit, 22 test
forge test --match-path 'test/fork/*' --fork-url aevum --evm-version shanghai
```

Skrip (Node ≥ 22, dari `scripts/`; salin `.env.example` ke `.env`):

```bash
npm install
npm run create-invoice   # INVOICE_LABEL=inv-1 AMOUNT=12.50 EXPIRES_IN=3600
npm run pay              # INVOICE_ID=0x…
npm run pay-gasless      # INVOICE_ID=0x…
npm run status           # INVOICE_ID=0x…  (tanpa INVOICE_ID: scan event InvoicePaid)
```

Fork lokal (uji end-to-end tanpa dana): `anvil --fork-url
https://rpc-test.qday.info --hardfork shanghai --chain-id 440050 --port 8555`,
lalu deploy via `forge script script/DeployInvoiceLink.s.sol --rpc-url
http://127.0.0.1:8555 --broadcast --unlocked --sender <throwaway>`.

## Deploy testnet (3 Des 2026, selesai)

```bash
cd contracts
forge script script/DeployInvoiceLink.s.sol --rpc-url aevum --broadcast --legacy --account invoicelink-test
```

Kontrak: `0xF34b15038D3235BA70E2Da10697E1BFAc4eA2da0`,
deploy tx `0x5fb2292a7ea05f02ce7f5721afc4289b57409d992a03fd616f1f3ca512edfc02`
(blok 4733250). Detail lengkap + semua tx hash demo:
[DEPLOY-2026-12-03.md](DEPLOY-2026-12-03.md).

## Fakta teknis

- Network: QDay Aevum Testnet, chain ID **44005**; RPC
  https://rpc-test.qday.info; explorer https://explorer-test.qday.info.
- **tUSD8** `0x456569838f1d43009A91ebA4263147Afd7233483` — ERC-20 6 desimal,
  EIP-2612 + EIP-3009; domain EIP-712 name "tUSD8", version "2".
- EVM **Shanghai** (tanpa opcode Cancun); eth_getLogs maks 1.000 blok/query.

## Kredit

Based on Aevum Starter Kit (MIT, © PQA Labs) — `contracts/src/Checkout.sol`
pola dasar, `MockUSD8`, `Signing`, dan helper viem di `scripts/src/lib.ts`
(chain, EIP-3009 typed data, chunked logs) diadaptasi dari kit. `InvoiceCheckout`,
test, dan skrip `create-invoice`/`pay`/`pay-gasless`/`status` ditulis untuk
proyek ini. Lisensi: MIT.

# InvoiceLink — test wallet (Aevum testnet ONLY)

Test wallet khusus proyek InvoiceLink. Bukan wallet Owner, bukan wallet
pribadi siapa pun — dibuat segar 27 Nov 2026 untuk challenge ini saja.

- **Address (publik):** `0x69fa8A3B05613381Cec7F3C9F74dfBd232Ba783B`
- **Keystore:** `invoicelink-test.keystore.json` (mode 600, terenkripsi scrypt)
- **Password:** `keystore-password.txt` (mode 600) — jangan pernah di-commit,
  jangan pernah dikirim lewat chat.
- **Dipakai via cast/forge:** `--account invoicelink-test`
  (salinan keystore ada di `~/.foundry/keystores/invoicelink-test`)

## Faucet (fase deploy, 3 Des)

Alamat ini masih **0 tQDAY / 0 tUSD8**. Yang dibutuhkan sebelum deploy:

| Kebutuhan | Jumlah | Jalur |
|---|---|---|
| tQDAY (gas deploy + demo tx) | 1 | Discord `/faucet <address>` |
| tUSD8 (saldo demo buyer) | 5 | Discord `/faucet <address>` (sama) |

Satu klaim Discord memberi **1 tQDAY + 5 tUSD8** (sekali per akun Discord &
per alamat). Deploy InvoiceCheckout < 0,01 tQDAY; tiap tx demo ~0,0001 tQDAY
di ~1 gwei — 1 tQDAY jauh lebih dari cukup. 5 tUSD8 cukup untuk invoice demo
beberapa tUSD8.

**Catatan:** klaim Discord butuh akun Discord yang tidak brand-new. Bila akun
Discord Owner tidak memenuhi syarat / tidak ada, alternatifnya web faucet
(faucet.qday.info) — tapi itu mensyaratkan alamat yang sama memegang sedikit
ETH/USDT/USDC di mainnet Ethereum, yang alamat baru ini tidak punya. Jadi
jalur Discord adalah rencananya; bila gagal, perlu keputusan Owner.

### Hasil (3 Des 2026) — faucet SUDAH diklaim 27 Nov

Klaim Discord sudah masuk sebelum fase deploy (27 Nov 2026 02:22 UTC),
diverifikasi on-chain 3 Des — tidak perlu klaim baru:

- 1 tQDAY: tx
  [`0x38fb2da49facabd9d7467378dd8f79ec41e39f64c73a214ead70b0d2531f46ac`](https://explorer-test.qday.info/tx/0x38fb2da49facabd9d7467378dd8f79ec41e39f64c73a214ead70b0d2531f46ac)
  (blok 4223054)
- 5 tUSD8: tx
  [`0x37f70f081c386388323c3fcd75821806db7b7b99cdb1fa85dc313cf8002d9d08`](https://explorer-test.qday.info/tx/0x37f70f081c386388323c3fcd75821806db7b7b99cdb1fa85dc313cf8002d9d08)
  (blok 4223054)

Pengirim: distributor faucet `0x10f844b5ffe23414b052f941778af508d9a1873f`.
Saldo akhir setelah deploy + demo 3 Des: ~0,949 tQDAY / 4,5 tUSD8.

## Wallet buyer demo (dibuat 3 Des 2026)

Wallet terpisah agar buyer ≠ merchant di event pembayaran on-chain.

- **Address (publik):** `0x21dBD2e2F2F67eF5eB8420Be7e0D823CAe6Dc7d7`
- **Keystore:** `invoicelink-buyer.keystore.json` (mode 600, password proyek
  yang sama di `keystore-password.txt`)
- **Dipakai via cast/forge:** `--account invoicelink-buyer`
  (salinan keystore ada di `~/.foundry/keystores/invoicelink-buyer`)
- **Dipakai via skrip viem:** `BUYER_KEY` di `scripts/.env`
- Dibiayai dari wallet test 3 Des: 0,05 tQDAY + 2 tUSD8, lalu top-up 2 tUSD8
  (lihat [DEPLOY-2026-12-03.md](../DEPLOY-2026-12-03.md)). Saldo akhir:
  ~0,0498 tQDAY / 0,5 tUSD8.

# Paeyme invoice payments on Starknet

A small Cairo contract that pays an invoice in USDC, straight from the customer to the merchant, and records which invoice it paid.

**Test network only, and not independently audited.** Don't use it with real money.

## Why

A plain token transfer says who paid and how much, but not which invoice it was for. This contract moves the USDC and records the invoice reference together, so a server can match the payment without guessing.

## How it works

The customer's wallet signs one transaction with two calls. Both happen, or neither does:

1. `approve` on USDC, for exactly the invoice amount
2. `pay(merchant, amount, reference)` on this contract

`pay` moves the USDC from the customer to the merchant and emits `InvoicePaid`.

- It holds no money, has no owner and can't be upgraded. The token is fixed when it is deployed.
- It refuses to pay the same merchant, amount and reference twice.
- All three are part of the key, so a tiny payment with someone else's reference can't block the real one.
- The approval is used up by the payment, so no spending permission is left.

`payer_of(merchant, amount, reference)` returns who paid, or zero.

**If you check payments on a server:** accept only this contract's address and the exact USDC address, and look for a matching USDC `Transfer` in the same transaction. Anyone can call `pay` with any reference, so compare the merchant, amount and reference with your own invoice.

## On Starknet Sepolia

| | |
|---|---|
| Contract | [`0x001869415de095f86d1ba38b43c5e27157b331da239041dffea635cc64af4735`](https://sepolia.starkscan.co/contract/0x001869415de095f86d1ba38b43c5e27157b331da239041dffea635cc64af4735) |
| Class hash | `0x00e2292da4b27b9443299628b73e5024d7e75bf4dd1c613096d6630bf76c38cd` |
| Token | Circle's test USDC, `0x0512feac6339ff7889822cb5aa2a86c848e9d392bb0e3e237c008674feed8343` |
| First invoice payment, our own test | [`0x04869dfd…b5cac`](https://sepolia.starkscan.co/tx/0x04869dfd11549217e04a701f654469082b5d2e08aa17fa3b30b4ba2f78ab5cac) |

See it used in the [Paeyme demo](https://demo.paeyme.com/?starknet), with [payment evidence](https://demo.paeyme.com/?starknet=evidence).

## Build and test

You need [Scarb](https://docs.swmansion.com/scarb/) 2.22.0, and Node 22 or later for the scripts.

```sh
scarb cairo-test
scarb --release build
npm ci
node scripts/verify.mjs target/release   # is your build what is deployed?
```

## Scripts

All of them use Starknet Sepolia only. Except for `verify`, they use a throwaway test account whose key is made on first use and kept in `~/.paeyme/starknet-test-key.json`. Never send real money to it.

| Script | What it does |
|---|---|
| `verify.mjs <build folder>` | Compares your build with the deployed contract |
| `status.mjs` | Shows the test account's address and balances |
| `fund.mjs` | Asks the Starknet Foundation's faucet for test STRK. For test USDC, use [Circle's faucet](https://faucet.circle.com) |
| `deploy.mjs <build folder>` | Deploys the contract, skipping anything already done |
| `pay.mjs <invoice link>` | Pays a Paeyme demo invoice the way a customer's wallet would |

## Licence

MIT. See [LICENSE](LICENSE).

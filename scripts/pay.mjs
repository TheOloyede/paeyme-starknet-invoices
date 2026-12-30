// Pays one Paeyme invoice from the throwaway test account, the way a customer's wallet would: one
// transaction that allows the exact amount and pays. Starknet Sepolia only.
//   node scripts/pay.mjs <invoice link or code>
import { account, provider, USDC } from "./common.mjs";

const CONTRACT = "0x001869415de095f86d1ba38b43c5e27157b331da239041dffea635cc64af4735";
const API = process.env.PAEYME_API ?? "https://vpiqewkfmerewictasky.supabase.co/functions/v1/starknet-payments";
const code = /[0-9a-f]{32}/.exec(process.argv[2] ?? "")?.[0];
if (!code) throw new Error("give an invoice link");
const ask = async (body) => {
  const response = await fetch(API, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  const answer = await response.json();
  if (!response.ok) throw new Error(`${response.status} ${answer.error}`);
  return answer;
};
const invoice = await ask({ action: "view_invoice", code });
if (!invoice.payable) throw new Error(`this invoice is ${invoice.status} and can't be paid`);
const { reference, to_address: to, amount, token, contract } = invoice.payment;
if (BigInt(token) !== BigInt(USDC) || BigInt(contract) !== BigInt(CONTRACT)) throw new Error("unexpected token or contract");
const units = BigInt(amount.replace(".", ""));
if (units > 20_000_000n) throw new Error("more than 20 test USDC");
const signer = await account();
const { transaction_hash: hash } = await signer.execute([
  { contractAddress: USDC, entrypoint: "approve", calldata: [contract, units, 0n] },
  { contractAddress: contract, entrypoint: "pay", calldata: [to, units, 0n, `0x${reference}`] },
]);
const sent = Date.now();
console.log({ invoice: invoice.number, amount, to, reference, hash });
for (let poll = 0; poll < 30; poll++) {
  const result = await ask({ action: "check_payment", reference, tx_hash: hash }).catch((error) => ({ state: error.message }));
  console.log(`${((Date.now() - sent) / 1000).toFixed(1)}s`, result.state, result.finality ?? "", result.reason ?? "");
  if (["confirmed", "needs_review", "failed", "no_match"].includes(result.state)) break;
  await new Promise((resolve) => setTimeout(resolve, 1500));
}
const receipt = await provider.getTransactionReceipt(hash);
console.log({ execution: receipt.execution_status, finality: receipt.finality_status, block: receipt.block_number });

// Puts the invoice contract on Starknet Sepolia. Safe to repeat: each step is skipped once done.
//   node scripts/deploy.mjs <folder with the release build>
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { hash } from "starknet";
import { account, exists, provider, SALT, USDC } from "./common.mjs";

const folder = process.argv[2];
const file = (end) => JSON.parse(readFileSync(join(folder, readdirSync(folder).find((name) => name.endsWith(end))), "utf8"));
const contract = file(".contract_class.json");
const casm = file(".compiled_contract_class.json");
const classHash = hash.computeContractClassHash(contract);
const address = hash.calculateContractAddressFromHash(SALT, classHash, [USDC], 0);
const signer = await account();
const declared = await signer.declareIfNot({ contract, casm });
if (declared.transaction_hash) {
  console.log("declare", declared.transaction_hash);
  await provider.waitForTransaction(declared.transaction_hash);
}
if (!await exists(address)) {
  const { transaction_hash: tx, address: made } = await signer.deployContract({ classHash, constructorCalldata: [USDC], salt: SALT, unique: false });
  console.log("deploy", tx, made);
  await provider.waitForTransaction(tx);
}
const [token] = await provider.callContract({ contractAddress: address, entrypoint: "token" });
console.log({ classHash, address, tokenIsUsdc: BigInt(token) === BigInt(USDC) });

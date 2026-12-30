// Checks that your own build of this code is what runs on Starknet Sepolia. Needs no key.
//   node scripts/verify.mjs <folder with the release build>
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { hash, RpcProvider } from "starknet";

const CONTRACT = "0x001869415de095f86d1ba38b43c5e27157b331da239041dffea635cc64af4735";
const provider = new RpcProvider({ nodeUrl: "https://starknet-sepolia-rpc.publicnode.com" });
const folder = process.argv[2];
const built = hash.computeContractClassHash(JSON.parse(readFileSync(join(folder, readdirSync(folder).find((name) => name.endsWith(".contract_class.json"))), "utf8")));
const deployed = await provider.getClassHashAt(CONTRACT);
const same = BigInt(built) === BigInt(deployed);
console.log({ built, deployed, same });
if (!same) process.exitCode = 1;

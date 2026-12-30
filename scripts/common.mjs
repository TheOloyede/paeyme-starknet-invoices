// Shared by the scripts here. Starknet Sepolia, the public test network, only.
// The throwaway test key lives outside the repository and is never printed.
import { readFileSync, writeFileSync, existsSync, mkdirSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { Account, CallData, ec, hash, RpcProvider, stark } from "starknet";

export const NODE = "https://starknet-sepolia-rpc.publicnode.com";
export const USDC = "0x0512feac6339ff7889822cb5aa2a86c848e9d392bb0e3e237c008674feed8343";
export const STRK = "0x04718f5a0fc34cc1af16a1cdee98ffb20c31f5cd61d6ab07201858f4287c938d";
// Fixed by the contract's code, the USDC address and this salt ("paey").
export const SALT = "0x70616579";
// Ready's published account, already on the network. Owner: one Starknet key. No guardian.
const ACCOUNT_CLASS = "0x073414441639dcd11d1846f287650a00c60c416b9d3ba45d31c651672125b2c2";
const FILE = join(homedir(), ".paeyme", "starknet-test-key.json");

// Estimates leave out the account's own signature check, so there is room to spare. Unused gas isn't charged.
const twice = { max_amount: 100, max_price_per_unit: 50 };
export const provider = new RpcProvider({ nodeUrl: NODE, resourceBoundsOverhead: { l1_gas: twice, l2_gas: twice, l1_data_gas: twice } });

export function testKey() {
  if (!existsSync(FILE)) {
    mkdirSync(join(homedir(), ".paeyme"), { recursive: true });
    writeFileSync(FILE, JSON.stringify({ network: "SN_SEPOLIA", purpose: "throwaway test payer", privateKey: stark.randomAddress() }), { mode: 0o600, flag: "wx" });
  }
  const { privateKey } = JSON.parse(readFileSync(FILE, "utf8"));
  const publicKey = ec.starkCurve.getStarkKey(privateKey);
  const constructor = [0, publicKey, 1];
  const address = hash.calculateContractAddressFromHash(publicKey, ACCOUNT_CLASS, constructor, 0);
  return { privateKey, publicKey, constructor, address };
}

export async function balance(token, address) {
  const [low, high] = await provider.callContract({ contractAddress: token, entrypoint: "balance_of", calldata: [address] });
  return BigInt(low) + (BigInt(high) << 128n);
}

export async function exists(address) {
  try {
    await provider.getClassHashAt(address);
    return true;
  } catch (error) {
    if (/not found/i.test(String(error?.message))) return false;
    throw error;
  }
}

// The test account, put on the network first if it isn't there yet.
export async function account() {
  if (await provider.getChainId() !== "0x534e5f5345504f4c4941") throw new Error("not Starknet Sepolia");
  const key = testKey();
  const signer = new Account({ provider, address: key.address, signer: key.privateKey });
  if (!await exists(key.address)) {
    const { transaction_hash: tx } = await signer.deployAccount({ classHash: ACCOUNT_CLASS, constructorCalldata: CallData.compile(key.constructor), addressSalt: key.publicKey });
    console.log("account", tx);
    await provider.waitForTransaction(tx);
  }
  return signer;
}

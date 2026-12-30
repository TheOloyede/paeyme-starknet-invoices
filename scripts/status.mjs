// Makes the throwaway test account if there is none, and says what it holds.
import { balance, exists, STRK, testKey, USDC } from "./common.mjs";
const { address } = testKey();
const [strk, usdc, live] = await Promise.all([balance(STRK, address), balance(USDC, address), exists(address)]);
console.log({ address: `0x${BigInt(address).toString(16).padStart(64, "0")}`, STRK: Number(strk) / 1e18, USDC: Number(usdc) / 1e6, onNetwork: live });

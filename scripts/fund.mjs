// Asks the Starknet Foundation's public faucet for test STRK, through its route for scripts.
import { createHash } from "node:crypto";
import { testKey } from "./common.mjs";
const API = "https://api.faucet.starknet.io/api/public-agent";
const ask = async (path, body) => {
  const response = await fetch(API + path, body ? { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) } : undefined);
  const answer = await response.json();
  if (!response.ok || !answer.data) throw new Error(`faucet ${response.status}: ${JSON.stringify(answer).slice(0, 300)}`);
  return answer.data;
};
const userAddress = `0x${BigInt(testKey().address).toString(16).padStart(64, "0")}`;
const { challengeId, powInputPrefix, difficulty } = await ask("/pow/challenge", { userAddress });
if (!(difficulty <= 28)) throw new Error(`difficulty ${difficulty} is too high`);
let nonce = 0;
for (; ; nonce++) {
  const digest = createHash("sha256").update(powInputPrefix + nonce).digest();
  if (Math.clz32(digest.readUInt32BE(0)) >= difficulty) break;
}
const { requestId, pollAfterSeconds } = await ask("/faucet/request", { userAddress, challengeId, nonce: String(nonce) });
for (let poll = 0; poll < 20; poll++) {
  await new Promise((resolve) => setTimeout(resolve, (pollAfterSeconds ?? 3) * 1000));
  const { jobStatus, txHash } = await ask(`/faucet/status/${requestId}`);
  console.log(jobStatus, txHash ?? "");
  if (["confirmed", "failed"].includes(jobStatus)) break;
}

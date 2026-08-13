// Degen -> Base NFT bridge relayer.
//
// Polls DegenBurnBridge on the Degen side, and for every new burn record
// mints a mirror NFT on the Base side with the exact same tokenURI, sent to
// the original holder. Idempotent: safe to restart at any time — progress is
// tracked in a cursor file AND double-checked on-chain via isMirrored().
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import { JsonRpcProvider, Wallet, Contract } from "ethers";

const cfg = {
  degenRpc: process.env.DEGEN_RPC ?? "http://127.0.0.1:8545",
  baseRpc: process.env.BASE_RPC ?? "http://127.0.0.1:8546",
  burnBridge: required("BURN_BRIDGE_ADDR"),
  mirror: required("MIRROR_ADDR"),
  relayerKey: required("RELAYER_PK"),
  pollMs: Number(process.env.POLL_MS ?? 5000),
  batch: Number(process.env.BATCH ?? 50),
  cursorFile: process.env.CURSOR_FILE ?? new URL("./cursor.json", import.meta.url).pathname,
  once: process.argv.includes("--once"),
};

function required(name) {
  const v = process.env[name];
  if (!v) {
    console.error(`missing required env var ${name}`);
    process.exit(1);
  }
  return v;
}

const BURN_ABI = [
  "function burnCount() view returns (uint256)",
  "function getBurns(uint256 start, uint256 count) view returns (tuple(address collection, uint256 tokenId, address holder, string tokenURI, uint64 timestamp)[])",
];
const MIRROR_ABI = [
  "function mint(address to, address originCollection, uint256 originTokenId, string uri) returns (uint256)",
  "function isMirrored(address originCollection, uint256 originTokenId) view returns (bool)",
];

const degen = new JsonRpcProvider(cfg.degenRpc);
const base = new JsonRpcProvider(cfg.baseRpc);
const relayer = new Wallet(cfg.relayerKey, base);
const burnBridge = new Contract(cfg.burnBridge, BURN_ABI, degen);
const mirror = new Contract(cfg.mirror, MIRROR_ABI, relayer);

const loadCursor = () =>
  existsSync(cfg.cursorFile) ? JSON.parse(readFileSync(cfg.cursorFile, "utf8")).next : 0;
const saveCursor = (next) => writeFileSync(cfg.cursorFile, JSON.stringify({ next }));

async function tick() {
  let cursor = loadCursor();
  const count = Number(await burnBridge.burnCount());
  while (cursor < count) {
    const page = await burnBridge.getBurns(cursor, cfg.batch);
    for (const rec of page) {
      const { collection, tokenId, holder, tokenURI } = rec;
      if (await mirror.isMirrored(collection, tokenId)) {
        console.log(`#${cursor} ${collection}/${tokenId} already mirrored, skipping`);
      } else {
        const tx = await mirror.mint(holder, collection, tokenId, tokenURI);
        const receipt = await tx.wait();
        console.log(
          `#${cursor} mirrored ${collection}/${tokenId} -> ${holder} (base tx ${receipt.hash})`
        );
      }
      cursor += 1;
      saveCursor(cursor);
    }
  }
}

console.log(`relayer up: watching ${cfg.burnBridge} (degen) -> ${cfg.mirror} (base) as ${relayer.address}`);
if (cfg.once) {
  await tick();
} else {
  for (;;) {
    try {
      await tick();
    } catch (err) {
      console.error("tick failed:", err.shortMessage ?? err.message);
    }
    await new Promise((r) => setTimeout(r, cfg.pollMs));
  }
}

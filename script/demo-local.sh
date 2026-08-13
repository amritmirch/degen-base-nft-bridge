#!/usr/bin/env bash
# End-to-end local demo of the Degen -> Base NFT bridge.
# Spins up two anvil chains (8545 = Degen sim, 8546 = Base sim), deploys the
# contracts, burns a demo NFT on "Degen", runs the relayer once, and verifies
# the mirror NFT on "Base" has the same holder and metadata.
set -euo pipefail
cd "$(dirname "$0")/.."

# anvil's default pre-funded dev keys (never use on a real network)
RELAYER_PK=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80
ALICE_PK=0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d
ALICE=0x70997970C51812dc3A010C7d01b50e0d17dc79C8

DEGEN=http://127.0.0.1:8545
BASE=http://127.0.0.1:8546

cleanup() { kill "${ANVIL1:-}" "${ANVIL2:-}" 2>/dev/null || true; }
trap cleanup EXIT

echo "==> starting local chains"
anvil --port 8545 --silent & ANVIL1=$!
anvil --port 8546 --silent & ANVIL2=$!
sleep 2

echo "==> deploying DegenBurnBridge + DemoNFT on Degen sim (8545)"
BURN_BRIDGE=$(forge create src/DegenBurnBridge.sol:DegenBurnBridge --rpc-url $DEGEN --private-key $RELAYER_PK --broadcast --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["deployedTo"])')
DEMO_NFT=$(forge create src/DemoNFT.sol:DemoNFT --rpc-url $DEGEN --private-key $RELAYER_PK --broadcast --json | python3 -c 'import json,sys;print(json.load(sys.stdin)["deployedTo"])')

echo "==> deploying BaseMirrorNFT on Base sim (8546)"
RELAYER_ADDR=$(cast wallet address $RELAYER_PK)
MIRROR=$(forge create src/BaseMirrorNFT.sol:BaseMirrorNFT --rpc-url $BASE --private-key $RELAYER_PK --broadcast --json --constructor-args "$RELAYER_ADDR" | python3 -c 'import json,sys;print(json.load(sys.stdin)["deployedTo"])')

echo "    burn bridge (degen): $BURN_BRIDGE"
echo "    demo nft    (degen): $DEMO_NFT"
echo "    mirror      (base):  $MIRROR"

URI="ipfs://QmDemoWarplet/42.json"
echo "==> alice mints demo NFT with uri $URI and burns it into the bridge"
cast send $DEMO_NFT "mint(string)" "$URI" --rpc-url $DEGEN --private-key $ALICE_PK >/dev/null
cast send $DEMO_NFT "approve(address,uint256)" $BURN_BRIDGE 0 --rpc-url $DEGEN --private-key $ALICE_PK >/dev/null
cast send $BURN_BRIDGE "burn(address,uint256)" $DEMO_NFT 0 --rpc-url $DEGEN --private-key $ALICE_PK >/dev/null
echo "    burnCount: $(cast call $BURN_BRIDGE 'burnCount()(uint256)' --rpc-url $DEGEN)"

echo "==> running relayer (single pass)"
rm -f server/cursor.json
DEGEN_RPC=$DEGEN BASE_RPC=$BASE BURN_BRIDGE_ADDR=$BURN_BRIDGE MIRROR_ADDR=$MIRROR \
  RELAYER_PK=$RELAYER_PK node server/relayer.mjs --once

echo "==> verifying mirror NFT on Base sim"
OWNER=$(cast call $MIRROR "ownerOf(uint256)(address)" 0 --rpc-url $BASE)
MURI=$(cast call $MIRROR "tokenURI(uint256)(string)" 0 --rpc-url $BASE)
echo "    mirror #0 owner: $OWNER (expected $ALICE)"
echo "    mirror #0 uri:   $MURI (expected \"$URI\")"

[ "$OWNER" = "$ALICE" ] || { echo "FAIL: owner mismatch"; exit 1; }
[ "$MURI" = "\"$URI\"" ] || [ "$MURI" = "$URI" ] || { echo "FAIL: uri mismatch"; exit 1; }
echo "==> ✅ end-to-end bridge verified: burn on Degen sim -> identical NFT on Base sim"

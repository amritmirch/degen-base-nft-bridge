# Degen → Base One-Way NFT Bridge

A minimal, auditable one-way bridge that moves NFTs from **Degen Chain** to **Base**, built for the [poidh bounty](https://poidh.xyz).

## How it works

```
Degen Chain                          off-chain                      Base
┌──────────────────┐          ┌────────────────────┐        ┌──────────────────┐
│ DegenBurnBridge  │  polls   │  relayer.mjs       │  mints │ BaseMirrorNFT    │
│  - burn(nft,id)  │ ◄─────── │  - reads burns[]   │ ─────► │  - same tokenURI │
│  - burns[] array │          │  - cursor + resume │        │  - origin pointer│
└──────────────────┘          └────────────────────┘        └──────────────────┘
```

1. **`DegenBurnBridge`** (Degen Chain): the user either calls `burn(collection, tokenId)` after an approval, **or** simply `safeTransferFrom`s the NFT straight into the contract. Either way the NFT is locked forever and a `BurnRecord { collection, tokenId, holder, tokenURI, timestamp }` is appended to a public array. The `tokenURI` is captured **at burn time**, so metadata survives verbatim even if the origin collection later changes or breaks.
2. **`server/relayer.mjs`** (centralized server, per the bounty spec): polls `burnCount()` / paginated `getBurns()`, and for every new record mints on Base to the original holder. Restart-safe: progress is tracked in a cursor file *and* re-checked on-chain via `isMirrored()`, so it can never double-mint or skip.
3. **`BaseMirrorNFT`** (Base): one collection holds all bridged NFTs (cheap, per the bounty spec). Each mirror token stores the exact original `tokenURI` plus an on-chain pointer to its origin `(collection, tokenId)`. Minting is `onlyOwner` (the relayer) and each origin NFT can only ever be mirrored once.

## Run the tests

```bash
forge test
```

8 tests cover: burn via approve, burn via safeTransfer, pagination, metadata/origin preservation, double-mint rejection, non-relayer rejection, and the full end-to-end loop.

## Run the full demo locally (no testnet funds needed)

```bash
cd server && npm install && cd ..
./script/demo-local.sh
```

This boots two anvil chains (a Degen sim and a Base sim), deploys everything, mints + burns a demo NFT, runs the relayer, and asserts the mirror NFT on "Base" has the identical holder and tokenURI.

## Deploy to testnet

```bash
export RELAYER_PK=<funded key>
export DEGEN_RPC=<degen or stand-in testnet rpc>
export BASE_RPC=https://sepolia.base.org

# Degen side
forge create src/DegenBurnBridge.sol:DegenBurnBridge --rpc-url $DEGEN_RPC --private-key $RELAYER_PK --broadcast
forge create src/DemoNFT.sol:DemoNFT --rpc-url $DEGEN_RPC --private-key $RELAYER_PK --broadcast

# Base side (constructor arg = relayer address)
forge create src/BaseMirrorNFT.sol:BaseMirrorNFT --rpc-url $BASE_RPC --private-key $RELAYER_PK --broadcast \
  --constructor-args $(cast wallet address $RELAYER_PK)

# relayer
BURN_BRIDGE_ADDR=<addr> MIRROR_ADDR=<addr> node server/relayer.mjs
```

> Degen Chain has no public testnet, so the testnet demo uses Base Sepolia as a stand-in for the Degen side. The contracts are chain-agnostic; mainnet deploy just swaps RPCs.

## Design notes

- **Why capture `tokenURI` on-chain at burn time?** It makes the burn record self-contained: the relayer never has to query the (now-abandoned) origin collection, and the bounty's "exact same metadata" requirement is enforced by construction.
- **Why an array + pagination instead of just events?** Per the bounty spec ("stores the NFT's data in an array so that the server can easily read it") — and it means the relayer needs no event indexer, just plain `eth_call`, which keeps it resilient on flaky RPCs.
- **Idempotency:** the mirror contract is the source of truth (`isMirrored`), the cursor file is just an optimization. Kill the relayer at any point and restart it; nothing double-mints.
- **Trust model:** intentionally centralized (bounty spec). The relayer key only holds mint rights on the mirror collection — it can never touch locked NFTs on Degen.

## License

MIT

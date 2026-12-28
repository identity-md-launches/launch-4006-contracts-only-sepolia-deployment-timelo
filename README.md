# TimeLockMerkleDropH16

Hour 16 of 24 in the cee.wtf Secret Santa (#simsanta) hourly drop, **Second Gasket Flip — (-6, 11, 14, 15) Satisfies Descartes**.

The vault records the first successful caller at each index during one 24-hour window. Claims cost no protocol fee and transfer no assets. Callers pay network gas. There is no token, mint, pool, pause, proxy, upgrade, or owner override of claims.

**A claim needs a real Merkle path, but the path is not bound to the caller or index.** `claim()` refuses an empty proof with `InvalidProof()`, because OpenZeppelin returns the supplied hash unchanged for an empty proof and the public root itself would otherwise pass. This assumes the organizer's tree has at least two leaves: a single-leaf tree (root equal to its leaf) cannot be claimed. `verifyLeaf()` keeps the specified predicate unchanged, so `verifyLeaf(MERKLE_ROOT, [])` still returns true. A published (leaf, proof) can still be copied or reused by anyone at other unused indices, and interior nodes pass with the tail of a path, because the brief's interface takes the leaf and index as free inputs and gives no leaf encoding. The record identifies who submitted first. Do not use it as evidence of identity, exclusive eligibility, or entitlement to funds. See [REVIEW.md](REVIEW.md) for the tests and limitations.

## Sepolia deployment

| Parameter | Value |
| --- | --- |
| Network | Sepolia, chain ID 11155111 |
| Application | `src/TimeLockMerkleDropH16.sol:TimeLockMerkleDropH16` |
| Launch kind | `evm_contracts`, one application |
| Constructor | No arguments, zero ETH, no initializer |
| Fixed sweep owner | `0x293a101C65A367263141E0F354f1c6fCD190CEf3` |
| `DROP_HOUR` | 16 |
| `UNLOCK_AT` | 1798707600 · 2026-12-31 09:00:00 UTC, inclusive |
| `EXPIRES_AT` | 1798794000 · 2027-01-01 09:00:00 UTC, exclusive |
| `MERKLE_ROOT` | `0x05eb6cadd39c90a55c030f3a1026ed500c93b7bf2146f0ed56d5f678427ce825` |
| `symbol()` and `totalSupply()` | `TLMD16` and `0` |

The owner is the launch owner named in the launch terms for this job (`$owner`, 0x293a…cef3 on Sepolia); since the brief requires zero constructor arguments it is a constant rather than an argument. Embedding it makes ownership independent of the creating factory and keeps deployment argument-free. Construction reads no clock and calls no outside contract. Late deployment shortens the usable window. Deployment at or after expiry succeeds with claims already closed.

The manifest step supplies the contract name and empty argument list. After review, the IMD deployer submits the attested creation bytecode through its factory. The operator should confirm the chain, owner, root, and times before launch and check the deployed code and getters before publishing the address. This project requires no wallet or transaction to build and test.

## Claim interface

- `isWindowOpen()` checks the inclusion block's timestamp against the half-open interval above. The window lasts exactly 86,400 seconds.
- `verifyLeaf(bytes32 leaf, bytes32[] proof)` works at any time. Supply a ready-to-use hash and siblings in leaf-to-root order. OpenZeppelin sorts each pair before Keccak hashing. The contract adds no hashing of the leaf, caller, or index.
- `claim(uint256 index, bytes32 leaf, bytes32[] proof)` accepts zero ETH. It checks the opening time, expiry, used index, then proof (an empty proof is always invalid). The matching errors are `NotYetUnlocked()`, `DropExpired()`, `AlreadyClaimed()`, and `InvalidProof()`, in that order.
- `isClaimed(index)` reads a bitmap with 256 indices per word. `claimRecord(index)` returns `(address claimant, bytes32 leaf, uint64 claimedAt)`, all zero for unused indices. Successful records are permanent.
- `DropClaimed(uint8 indexed dropHour, uint256 indexed index, address indexed claimant, bytes32 leaf, uint64 claimedAt)` logs the same record with hour 16.

## After launch

There is no setup transaction. The organizer can distribute the intended indices, hashes, and proofs off-chain. Clients should verify the contract address, check the window and index, then confirm the mined event. Transaction submission before expiry does not guarantee inclusion before expiry.

The vault accepts optional ETH via empty calldata. Depositors receive no refund rights. At or after expiry only `owner()` may call `sweepAfterExpiry(address payable to)`. The owner chooses a payable recipient other than zero or the vault. A positive balance is sent in full, with a `Swept(to, amount)` event. A failed transfer reverts the entire transaction and the owner can retry. An empty sweep skips the call. Later deposits can be swept again. The owner cannot be rotated or recovered, so loss of control can strand ETH. There is no token rescue function.

## Offline verification

Foundry uses Cancun, 200 optimizer runs, and no CBOR metadata or bytecode hash. The contract uses Solidity `^0.8.24`. The default profile pins 0.8.26 for the supplied launch checks, which specify that exact version. The `solidity_824` profile pins 0.8.24 to build and test the requested version directly. Cache the corresponding compiler before running offline.

```sh
forge build --offline --sizes
forge test --offline --fuzz-seed 0xc65f45b1562a24e9ad09e18b36f9d47146a183f06f6f242c6f8fe8f770aacbbc
forge fmt --check
FOUNDRY_PROFILE=solidity_824 forge build --offline --sizes
FOUNDRY_PROFILE=solidity_824 forge test --offline
```

The four imported source files from `@openzeppelin/contracts` 5.4.0 and its [MIT license](lib/openzeppelin-contracts/LICENSE) are included under `lib/openzeppelin-contracts/`. Tests use a local interface to Foundry cheatcodes; forge-std 1.9.7 (MIT/Apache-2.0) is vendored under `lib/forge-std/` for review proofs. Success-path tests deploy the shipped creation code with the root literal replaced by the root of a synthetic four-leaf tree, since no leaves of the launch root were supplied. No submodules, remote dependencies, RPC, file permissions, or FFI are required.

# Hour 16 implementation review

This is a local review of the vault, its OpenZeppelin dependencies, and the Foundry tests. Independent review and deployment remain with the launch process.

## Claim eligibility

**Empty proofs are refused (review finding b4d0fd28).** OpenZeppelin starts the proof fold at the supplied leaf, so with no siblings `verify([], MERKLE_ROOT, MERKLE_ROOT)` is true and the public root admitted any caller at any index. `claim()` now reverts `InvalidProof()` when `proof.length == 0`; `verifyLeaf()` is unchanged. `testLaunchRootWithEmptyProofIsRejected` and `testFuzzEmptyProofNeverClaims` cover this, and the reviewer's proof passes. Assumption: the organizer's tree has at least two leaves.

**Remaining limitation (advisory finding 8ae84204).** The verified leaf depends on neither the caller nor the index, so a published (leaf, proof) can be reused at other unused indices or front-run, and interior nodes pass as leaves. `testSameProofAcrossBitmapBoundaryAndDifferentCallers` shows the reuse. Closing it needs a leaf encoding derived from (index, msg.sender) that matches how the organizer built the tree; the brief supplies only the root and fixes `leaf` as a caller input, so that is the requester's decision. The record shows who submitted first, not who was entitled.

## Custody and timing

- The only outgoing call is the post-expiry ETH sweep. The launch address is fixed in code and cannot change the window, rewrite a record, or delegate its role. The owner is trusted to choose the recipient of all ETH. The vault tracks no depositor liabilities.
- The sweep checks the sender, time, and recipient. It emits before sending and reverts on call failure, rolling back the event. OpenZeppelin's guard remains entered throughout the callback. A test installs receiver code at the owner in the local EVM and checks the nested revert selector. A separate test proves that a rejected sweep leaves the full balance available for retry.
- The inclusive lower bound and exclusive upper bound are intentional. The last accepted timestamp is 1798793999, which fits in `uint64`. The timestamp conversion happens only after both bounds pass. Block inclusion time controls the result, so an exact last-second block cannot be assumed.

## Verification

| Check | Local result |
| --- | --- |
| Offline build and test with the assignment seed | 24 tests passed on each of solc 0.8.26 and 0.8.24, including 1,000 runs per fuzz test |
| Second seed `0x17bf80dce16dcdb80d1c3599752111ff231e2abf7e24f5e296fb4293994e1b7f` | 10,000 runs per fuzz test on 0.8.26, all passed |
| Stateful invariant | 256 runs of 64 calls, tracking ETH in and out, the first claim, and zero supply |
| Launch build size | 2,249 bytes of runtime and 2,281 bytes of creation code on 0.8.26 |
| Local deployment rehearsal | CREATE2 after expiry matched its predicted address, preserved the fixed owner, and rejected claims |
| Bytecode inspection | No unresolved links or reachable DELEGATECALL, CALLCODE, or SELFDESTRUCT under the supplied runtime scan rules |
| Formatting and static analysis | `forge fmt --check` passed. Slither reported zero high or medium findings |

Slither initially flagged an equality check against the vault balance. The sweep now explicitly sends only positive balances. Foundry warns about clock comparisons, the timestamp cast, the claim event, and the external ETH call. The time checks implement the specified interval. The claim path uses only internal library functions and performs no external interaction. Only the sweep can call a recipient, with the guard active and the result checked.

The brief supplied the root alone. The success tests deploy the shipped creation code with the root literal replaced by a synthetic four-leaf root; all four two-level paths claim, and changed leaves, altered or extra siblings and empty proofs are rejected. The unmodified launch build is tested for its parameters and for rejecting the root with an empty proof. This does not validate any organizer-issued proof against the launch root. The organizer should verify those paths before distribution. No live transactions or verifier-managed deployment checks were run.

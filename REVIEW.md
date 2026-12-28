# Hour 16 implementation review

This is a local review of the vault, its OpenZeppelin dependencies, and the Foundry tests. Independent review and deployment remain with the launch process.

## Claim eligibility

**The specified proof check permits public claims at every unused index.** At `UNLOCK_AT`, two different callers can each submit `MERKLE_ROOT` with an empty proof for indices 255 and 256. Both calls succeed. The first index then rejects any further claim. The test `testSameProofAcrossBitmapBoundaryAndDifferentCallers` reproduces this behavior.

OpenZeppelin starts the proof fold at the supplied leaf. With no siblings it compares that value directly to the root. The interface also gives the verifier no way to check who a leaf belongs to or which index it represents. A third party can take a planned index before the intended participant. This affects attribution even though there is no claim payout.

The implementation preserves the requested predicate and per-index uniqueness. Any application requiring exclusive eligibility would need an agreed leaf encoding that the contract derives from the caller and index, plus a corresponding tree and proofs. Simply forbidding empty proofs would still leave proof reuse.

## Custody and timing

- The only outgoing call is the post-expiry ETH sweep. The launch address is fixed in code and cannot change the window, rewrite a record, or delegate its role. The owner is trusted to choose the recipient of all ETH. The vault tracks no depositor liabilities.
- The sweep checks the sender, time, and recipient. It emits before sending and reverts on call failure, rolling back the event. OpenZeppelin's guard remains entered throughout the callback. A test installs receiver code at the owner in the local EVM and checks the nested revert selector. A separate test proves that a rejected sweep leaves the full balance available for retry.
- The inclusive lower bound and exclusive upper bound are intentional. The last accepted timestamp is 1798793999, which fits in `uint64`. The timestamp conversion happens only after both bounds pass. Block inclusion time controls the result, so an exact last-second block cannot be assumed.

## Verification

| Check | Local result |
| --- | --- |
| Offline build and test with the assignment seed | 20 tests passed on each of solc 0.8.26 and 0.8.24, including 1,000 runs per fuzz test |
| Second seed `0x17bf80dce16dcdb80d1c3599752111ff231e2abf7e24f5e296fb4293994e1b7f` | 10,000 runs per fuzz test on 0.8.26, all passed |
| Stateful invariant | 256 runs of 64 calls, tracking ETH in and out, the first claim, and zero supply |
| Launch build size | 2,249 bytes of runtime and 2,281 bytes of creation code on 0.8.26 |
| Local deployment rehearsal | CREATE2 after expiry matched its predicted address, preserved the fixed owner, and rejected claims |
| Bytecode inspection | No unresolved links or reachable DELEGATECALL, CALLCODE, or SELFDESTRUCT under the supplied runtime scan rules |
| Formatting and static analysis | `forge fmt --check` passed. Slither reported zero high or medium findings |

Slither initially flagged an equality check against the vault balance. The sweep now explicitly sends only positive balances. Foundry warns about clock comparisons, the timestamp cast, the claim event, and the external ETH call. The time checks implement the specified interval. The claim path uses only internal library functions and performs no external interaction. Only the sweep can call a recipient, with the guard active and the result checked.

The brief supplied the root alone. The shipped success tests use the actual root with the empty proof and test rejection of a changed leaf or extra sibling. A separate temporary build with a synthetic four-leaf root accepted all four two-level paths and rejected altered siblings. This does not validate any organizer-issued proof against the launch root. The organizer should verify those paths before distribution. No live transactions or verifier-managed deployment checks were run.

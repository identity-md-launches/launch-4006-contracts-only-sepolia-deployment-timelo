// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimeLockMerkleDropH16} from "../src/TimeLockMerkleDropH16.sol";
import {DropTestBase} from "./DropTestBase.sol";
import {VaultHandler} from "./VaultInvariant.t.sol";

/// @dev Reuse the original deposit, advance, claim at index 16 and sweep to Bob actions.
contract DropSequenceHandler is VaultHandler {
    struct FirstClaim {
        address account;
        uint64 at;
    }

    // Revisit a small set often enough to exercise contention within and across words.
    uint256[6] private indices = [uint256(0), 1, 255, 256, 257, type(uint256).max];
    FirstClaim[6] private first;
    uint256 public paidToAlice;

    constructor(TimeLockMerkleDropH16 vault) VaultHandler(vault) {}

    function checkpoint() external {
        if (block.timestamp < OPEN) vm.warp(OPEN);
        else if (block.timestamp < OPEN + 12 hours) vm.warp(OPEN + 12 hours);
        else if (block.timestamp < CLOSE - 1) vm.warp(CLOSE - 1);
        else if (block.timestamp < CLOSE) vm.warp(CLOSE);
        else vm.warp(block.timestamp + 1 days);
    }

    function compete(uint8 choice, bool asOwner, uint8 kind) external {
        uint256 position = choice % indices.length;
        address caller = asOwner ? OWNER : ALICE;
        bool valid = kind % 4 < 2;
        bytes32 leaf = _leaf();
        bytes32[] memory proof = _path();
        if (kind % 4 == 2) {
            leaf = bytes32(0);
        } else if (!valid) {
            // The root satisfies the raw Merkle predicate with no siblings, but must never claim.
            leaf = _treeRoot();
            proof = new bytes32[](0);
        }

        bytes4 expectedError;
        if (block.timestamp < OPEN) expectedError = TimeLockMerkleDropH16.NotYetUnlocked.selector;
        else if (block.timestamp >= CLOSE) expectedError = TimeLockMerkleDropH16.DropExpired.selector;
        else if (first[position].at != 0) expectedError = TimeLockMerkleDropH16.AlreadyClaimed.selector;
        else if (!valid) expectedError = TimeLockMerkleDropH16.InvalidProof.selector;

        if (expectedError != 0) vm.expectRevert(expectedError);
        vm.prank(caller);
        drop.claim(indices[position], leaf, proof);
        if (expectedError == 0) first[position] = FirstClaim(caller, uint64(block.timestamp));
    }

    function sweepToAlternateRecipient(bool reject) external {
        // This handler has no payable fallback. Empty sweeps should never call it.
        address payable recipient = reject ? payable(address(this)) : payable(ALICE);
        uint256 available = funded - paid;
        if (block.timestamp < CLOSE) {
            vm.expectRevert(TimeLockMerkleDropH16.NotYetExpired.selector);
        } else if (reject && available != 0) {
            vm.expectRevert(TimeLockMerkleDropH16.SweepFailed.selector);
        }
        vm.prank(OWNER);
        drop.sweepAfterExpiry(recipient);
        if (block.timestamp >= CLOSE && !reject) {
            paidToAlice += available;
            paid += available;
        }
    }

    function expectedClaims() external view returns (uint256[6] memory, FirstClaim[6] memory) {
        return (indices, first);
    }
}

contract DropSequenceInvariantTest is DropTestBase {
    DropSequenceHandler private handler;

    function setUp() public override {
        super.setUp();
        vm.warp(OPEN - 1);
        handler = new DropSequenceHandler(drop);
        handler.deposit(1 wei);
    }

    function targetContracts() external view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    function invariant_firstRecordsAndEveryWeiSurviveMixedCalls() public view {
        (uint256[6] memory indices, DropSequenceHandler.FirstClaim[6] memory claims) = handler.expectedClaims();
        for (uint256 i; i < indices.length; ++i) {
            _assertRecord(indices[i], claims[i].account, claims[i].at);
        }
        _assertRecord(16, handler.firstCaller(), handler.firstTime());
        assert(drop.isWindowOpen() == (block.timestamp >= OPEN && block.timestamp < CLOSE));
        assert(drop.totalSupply() == 0 && drop.owner() == OWNER);

        assert(ALICE.balance == handler.paidToAlice());
        assert(ALICE.balance + BOB.balance == handler.paid());
        assert(address(drop).balance + ALICE.balance + BOB.balance == handler.funded());
        if (block.timestamp < CLOSE) assert(address(drop).balance == handler.funded());
    }

    /// @dev Even a sequence ending in a failed payout must leave all remaining ETH recoverable.
    function afterInvariant() public {
        if (vm.getBlockTimestamp() < CLOSE) vm.warp(CLOSE);
        handler.sweep(true);
        assert(address(drop).balance == 0);
        invariant_firstRecordsAndEveryWeiSurviveMixedCalls();
    }
}

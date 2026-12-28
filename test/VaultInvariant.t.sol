// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimeLockMerkleDropH16} from "../src/TimeLockMerkleDropH16.sol";
import {DropFixture, DropTestBase} from "./DropTestBase.sol";

/// @dev The model uses the specified times and observed deposits, independent of the vault's views.
contract VaultHandler is DropFixture {
    uint256 public funded;
    uint256 public paid;
    address public firstCaller;
    uint64 public firstTime;

    constructor(TimeLockMerkleDropH16 vault) {
        drop = vault;
    }

    function advance(uint32 secondsToAdd) external {
        vm.warp(block.timestamp + secondsToAdd % 6 hours);
    }

    function deposit(uint96 amount) external {
        _deposit(amount);
        funded += amount;
    }

    function claim(bool asAlice) external {
        address caller = asAlice ? ALICE : BOB;
        if (block.timestamp < OPEN) {
            vm.expectRevert(TimeLockMerkleDropH16.NotYetUnlocked.selector);
        } else if (block.timestamp >= CLOSE) {
            vm.expectRevert(TimeLockMerkleDropH16.DropExpired.selector);
        } else if (firstTime != 0) {
            vm.expectRevert(TimeLockMerkleDropH16.AlreadyClaimed.selector);
        } else {
            firstTime = uint64(block.timestamp);
            firstCaller = caller;
        }
        vm.prank(caller);
        drop.claim(16, ROOT, new bytes32[](0));
    }

    function sweep(bool asOwner) external {
        if (!asOwner) {
            vm.expectRevert(TimeLockMerkleDropH16.NotOwner.selector);
        } else if (block.timestamp < CLOSE) {
            vm.expectRevert(TimeLockMerkleDropH16.NotYetExpired.selector);
        } else {
            paid = funded;
        }
        vm.prank(asOwner ? OWNER : ALICE);
        drop.sweepAfterExpiry(BOB);
    }
}

contract VaultInvariantTest is DropTestBase {
    VaultHandler private handler;

    function setUp() public override {
        super.setUp();
        vm.warp(OPEN - 1);
        handler = new VaultHandler(drop);
    }

    function targetContracts() external view returns (address[] memory targets) {
        targets = new address[](1);
        targets[0] = address(handler);
    }

    function invariant_conservesEthAndPreservesFirstClaim() public view {
        assert(address(drop).balance == handler.funded() - handler.paid());
        assert(BOB.balance == handler.paid());
        if (block.timestamp < CLOSE) assert(BOB.balance == 0);
        _assertRecord(16, handler.firstCaller(), handler.firstTime());
        assert(drop.totalSupply() == 0);
    }
}

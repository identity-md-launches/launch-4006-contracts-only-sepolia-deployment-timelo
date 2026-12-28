// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {TimeLockMerkleDropH16} from "../src/TimeLockMerkleDropH16.sol";
import {DropTestBase} from "./DropTestBase.sol";

contract RejectEther {
    receive() external payable {
        revert("refused");
    }
}

contract CallbackOwner {
    bytes4 public nestedError;

    receive() external payable {
        try TimeLockMerkleDropH16(payable(msg.sender)).sweepAfterExpiry(payable(address(this))) {
            revert("nested sweep succeeded");
        } catch (bytes memory reason) {
            nestedError = bytes4(reason);
        }
    }
}

contract SweepTest is DropTestBase {
    event Swept(address indexed to, uint256 amount);

    function testFundsLockedUntilExactExpiryAndClaimsPayNothing() public {
        _deposit(3 ether);
        vm.warp(OPEN - 1);
        vm.expectRevert(TimeLockMerkleDropH16.NotYetExpired.selector);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);

        vm.warp(CLOSE - 1);
        vm.prank(ALICE);
        drop.claim(7, ROOT, new bytes32[](0));
        assert(ALICE.balance == 0);
        vm.expectRevert(TimeLockMerkleDropH16.NotYetExpired.selector);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);
        assert(address(drop).balance == 3 ether);

        vm.warp(CLOSE);
        vm.expectEmit(true, false, false, true, address(drop));
        emit Swept(BOB, 3 ether);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);
        assert(BOB.balance == 3 ether);
        assert(address(drop).balance == 0);
        _assertRecord(7, ALICE, CLOSE - 1);
    }

    function testCreatorAndClaimantCannotSweep() public {
        vm.warp(OPEN);
        vm.prank(ALICE);
        drop.claim(0, ROOT, new bytes32[](0));
        _deposit(1 ether);
        vm.warp(CLOSE);
        vm.expectRevert(TimeLockMerkleDropH16.NotOwner.selector);
        drop.sweepAfterExpiry(BOB);
        vm.expectRevert(TimeLockMerkleDropH16.NotOwner.selector);
        vm.prank(ALICE);
        drop.sweepAfterExpiry(payable(ALICE));
        assert(address(drop).balance == 1 ether);
    }

    function testZeroAndSelfRecipientsRevert() public {
        vm.warp(CLOSE + 1);
        _deposit(10);
        vm.expectRevert(TimeLockMerkleDropH16.InvalidRecipient.selector);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(payable(address(0)));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidRecipient.selector);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(payable(address(drop)));
        assert(address(drop).balance == 10);
    }

    function testRejectedTransferRollsBackAndOwnerCanRetry() public {
        address payable rejecting = payable(address(new RejectEther()));
        vm.warp(CLOSE);
        _deposit(1 ether);
        vm.expectRevert(TimeLockMerkleDropH16.SweepFailed.selector);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(rejecting);
        assert(address(drop).balance == 1 ether);
        assert(rejecting.balance == 0);

        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);
        assert(BOB.balance == 1 ether);
        assert(address(drop).balance == 0);
    }

    function testGuardRejectsReentryEvenFromOwner() public {
        // Simulate an owner with a payable callback so access control alone cannot pass this test.
        vm.etch(OWNER, address(new CallbackOwner()).code);
        vm.warp(CLOSE);
        _deposit(1 ether);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(payable(OWNER));
        assert(CallbackOwner(payable(OWNER)).nestedError() == ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        assert(OWNER.balance == 1 ether);
        assert(address(drop).balance == 0);
    }

    function testEmptySweepSkipsCallbackAndLateDepositsRemainRecoverable() public {
        address payable rejecting = payable(address(new RejectEther()));
        vm.warp(CLOSE);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(rejecting);
        _deposit(1);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);
        vm.warp(CLOSE + 1 days);
        _deposit(2);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);
        assert(BOB.balance == 3);
        assert(address(drop).balance == 0);
    }

    function testFuzzSweepOnlyByOwnerAfterExpiry(address sender, uint96 amount, uint64 offset) public {
        _deposit(amount);
        vm.warp(offset % CLOSE);
        vm.expectRevert(TimeLockMerkleDropH16.NotYetExpired.selector);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);

        vm.warp(uint256(CLOSE) + offset);
        if (sender != OWNER) {
            vm.expectRevert(TimeLockMerkleDropH16.NotOwner.selector);
            vm.prank(sender);
            drop.sweepAfterExpiry(BOB);
        }
        assert(address(drop).balance == amount);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);
        assert(BOB.balance == amount);
        assert(address(drop).balance == 0);
    }
}

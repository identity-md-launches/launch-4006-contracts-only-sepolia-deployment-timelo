// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimeLockMerkleDropH16} from "../src/TimeLockMerkleDropH16.sol";
import {DropTestBase, Vm} from "./DropTestBase.sol";

contract DropLifecycleTest is DropTestBase {
    function _expectUnknownSelector(bytes memory data) private {
        vm.prank(OWNER);
        (bool success, bytes memory result) = address(drop).call(data);
        assert(!success && result.length == 0);
    }

    function testOwnerCannotPauseMintUpgradeOrChangeClaimTerms() public {
        vm.warp(OPEN);
        _expectUnknownSelector(abi.encodeWithSignature("pause()"));
        _expectUnknownSelector(abi.encodeWithSignature("mint(address,uint256)", ALICE, 1));
        _expectUnknownSelector(abi.encodeWithSignature("transferOwnership(address)", ALICE));
        _expectUnknownSelector(abi.encodeWithSignature("setMerkleRoot(bytes32)", keccak256("replacement")));
        _expectUnknownSelector(abi.encodeWithSignature("upgradeTo(address)", address(this)));
        _expectUnknownSelector(abi.encodeWithSignature("upgradeToAndCall(address,bytes)", address(this), bytes("")));

        assert(drop.owner() == OWNER && drop.totalSupply() == 0);
        assert(drop.MERKLE_ROOT() == ROOT && drop.isWindowOpen());
        vm.prank(ALICE);
        drop.claim(0, ROOT, new bytes32[](0));
        _assertRecord(0, ALICE, OPEN);
    }

    function testDeploymentAtZeroAndBeyondUint64() public {
        vm.warp(0);
        drop = new TimeLockMerkleDropH16();
        assert(!drop.isWindowOpen());
        vm.expectRevert(TimeLockMerkleDropH16.NotYetUnlocked.selector);
        drop.claim(0, ROOT, new bytes32[](0));

        // Narrowing the timestamp before enforcing the deadline would reopen the vault here.
        vm.warp((uint256(1) << 64) + OPEN);
        drop = new TimeLockMerkleDropH16();
        assert(!drop.isWindowOpen());
        vm.expectRevert(TimeLockMerkleDropH16.DropExpired.selector);
        drop.claim(0, ROOT, new bytes32[](0));
        _assertRecord(0, address(0), 0);
        _deposit(1 wei);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);
        assert(BOB.balance == 1 wei);

        vm.warp(type(uint256).max);
        drop = new TimeLockMerkleDropH16();
        assert(drop.owner() == OWNER && !drop.isWindowOpen());
        vm.expectRevert(TimeLockMerkleDropH16.DropExpired.selector);
        drop.claim(0, ROOT, new bytes32[](0));
    }

    function testClaimAttributionAndSweepAuthorityUseImmediateCaller() public {
        _deposit(1 ether);
        bytes32[] memory proof = new bytes32[](0);
        uint256 index = 1 << 255;

        vm.warp(OPEN - 1);
        vm.expectRevert(TimeLockMerkleDropH16.NotYetUnlocked.selector);
        vm.prank(OWNER);
        drop.claim(index, ROOT, proof);

        vm.warp(OPEN);
        vm.recordLogs();
        vm.prank(ALICE, OWNER);
        drop.claim(index, ROOT, proof);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assert(logs.length == 1 && logs[0].emitter == address(drop));
        bytes32[] memory topics = logs[0].topics;
        assert(topics.length == 4);
        assert(topics[0] == keccak256("DropClaimed(uint8,uint256,address,bytes32,uint64)"));
        assert(uint256(topics[1]) == 16 && uint256(topics[2]) == index);
        assert(topics[3] == bytes32(uint256(uint160(ALICE))));
        assert(keccak256(logs[0].data) == keccak256(abi.encode(ROOT, OPEN)));
        _assertRecord(index, ALICE, OPEN);

        vm.warp(CLOSE - 1);
        vm.expectRevert(TimeLockMerkleDropH16.AlreadyClaimed.selector);
        vm.prank(OWNER);
        drop.claim(index, ROOT, proof);
        vm.expectRevert(TimeLockMerkleDropH16.NotYetExpired.selector);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);

        vm.warp(CLOSE);
        vm.expectRevert(TimeLockMerkleDropH16.DropExpired.selector);
        vm.prank(OWNER);
        drop.claim(index, ROOT, proof);
        vm.expectRevert(TimeLockMerkleDropH16.NotOwner.selector);
        vm.prank(ALICE, OWNER);
        drop.sweepAfterExpiry(BOB);
        assert(address(drop).balance == 1 ether && BOB.balance == 0);

        vm.prank(OWNER, ALICE);
        drop.sweepAfterExpiry(BOB);
        assert(address(drop).balance == 0 && BOB.balance == 1 ether);
        _assertRecord(index, ALICE, OPEN);
    }

    function testEtherMustBeSentSeparatelyFromClaimsAndSweeps() public {
        _deposit(2 ether);
        vm.deal(ALICE, 1 wei);
        vm.warp(CLOSE - 1);
        vm.prank(ALICE);
        (bool claimed,) = address(drop).call{value: 1 wei}(abi.encodeCall(drop.claim, (0, ROOT, new bytes32[](0))));
        assert(!claimed && ALICE.balance == 1 wei);
        _assertRecord(0, address(0), 0);

        vm.prank(ALICE);
        drop.claim(0, ROOT, new bytes32[](0));
        assert(address(drop).balance == 2 ether && ALICE.balance == 1 wei);
        vm.warp(CLOSE);
        vm.deal(OWNER, 1 wei);
        vm.prank(OWNER);
        (bool swept,) = address(drop).call{value: 1 wei}(abi.encodeCall(drop.sweepAfterExpiry, (BOB)));
        assert(!swept && OWNER.balance == 1 wei);
        assert(address(drop).balance == 2 ether && BOB.balance == 0);
        _assertRecord(0, ALICE, CLOSE - 1);
    }
}

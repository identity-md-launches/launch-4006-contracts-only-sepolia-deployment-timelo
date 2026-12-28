// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimeLockMerkleDropH16} from "../src/TimeLockMerkleDropH16.sol";
import {DropTestBase} from "./DropTestBase.sol";

contract ProofAndBitmapTest is DropTestBase {
    function testFuzzRejectedProofLeavesIndexAvailable(uint256 index, uint8 bit, bytes32[] memory siblings) public {
        bytes32 changed = ROOT ^ bytes32(uint256(1) << bit);
        bytes32[] memory empty = new bytes32[](0);
        // A path containing the root as a sibling must still be folded all the way to its end.
        if (siblings.length == 0) siblings = new bytes32[](1);
        siblings[index % siblings.length] = ROOT;

        vm.warp(OPEN - 1);
        assert(!drop.verifyLeaf(changed, empty));
        assert(!drop.verifyLeaf(ROOT, siblings));

        vm.warp(OPEN);
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        vm.prank(ALICE);
        drop.claim(index, changed, empty);
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        vm.prank(ALICE);
        drop.claim(index, ROOT, siblings);
        assert(!drop.verifyLeaf(changed, siblings));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        vm.prank(ALICE);
        drop.claim(index, changed, siblings);
        _assertRecord(index, address(0), 0);

        vm.warp(CLOSE - 1);
        vm.prank(BOB);
        drop.claim(index, ROOT, empty);
        vm.expectRevert(TimeLockMerkleDropH16.AlreadyClaimed.selector);
        vm.prank(ALICE);
        drop.claim(index, changed, siblings);

        vm.warp(CLOSE);
        assert(!drop.verifyLeaf(ROOT, siblings));
        assert(drop.verifyLeaf(ROOT, empty));
        _assertRecord(index, BOB, CLOSE - 1);
    }

    // Discover the word through the getter, without assuming a storage slot for the inherited guard.
    function _bitmapSlot(uint256 index) private returns (bytes32) {
        vm.record();
        drop.isClaimed(index);
        (bytes32[] memory reads,) = vm.accesses(address(drop));
        assert(reads.length == 1);
        return reads[0];
    }

    function testFuzzBitmapPacksBitsAndKeepsHighIndexBits(uint248 bucket, uint8 offset) public {
        uint256 base = uint256(bucket) << 8;
        uint256 index = base + offset;
        uint256 other = index ^ (uint256(1) << 255);
        bytes32 word = _bitmapSlot(index);
        assert(_bitmapSlot(base) == word && _bitmapSlot(base + 255) == word);
        assert(_bitmapSlot(other) != word);

        vm.warp(OPEN);
        vm.prank(ALICE);
        drop.claim(index, ROOT, new bytes32[](0));
        uint256 mask = uint256(1) << offset;
        assert(uint256(vm.load(address(drop), word)) == mask);
        _assertRecord(other, address(0), 0);

        uint256 neighbor = index ^ 1;
        vm.warp(OPEN + 1);
        vm.prank(BOB);
        drop.claim(neighbor, ROOT, new bytes32[](0));
        vm.prank(OWNER);
        drop.claim(other, ROOT, new bytes32[](0));
        assert(uint256(vm.load(address(drop), word)) == (mask | (uint256(1) << (offset ^ 1))));
        assert(uint256(vm.load(address(drop), _bitmapSlot(other))) == mask);
        _assertRecord(index, ALICE, OPEN);
        _assertRecord(neighbor, BOB, OPEN + 1);
        _assertRecord(other, OWNER, OPEN + 1);
        _assertRecord(other ^ 1, address(0), 0);
    }
}

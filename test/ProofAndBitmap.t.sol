// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimeLockMerkleDropH16} from "../src/TimeLockMerkleDropH16.sol";
import {DropTestBase} from "./DropTestBase.sol";

contract ProofAndBitmapTest is DropTestBase {
    function _expectInvalid(uint256 index, bytes32 leaf, bytes32[] memory proof) private {
        assert(!drop.verifyLeaf(leaf, proof));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        vm.prank(ALICE);
        drop.claim(index, leaf, proof);
        assert(!drop.isClaimed(index));
    }

    function _checkEveryLeafAt(uint64 timestamp) private {
        vm.warp(timestamp);
        for (uint256 i; i < 4; ++i) {
            bytes32 leaf = _leafAt(i);

            // Each one-place mistake is refused while the correct path below still succeeds.
            _expectInvalid(i, _leafAt(i ^ 1), _pathFor(i));
            _expectInvalid(i, _leafAt(i ^ 2), _pathFor(i));
            for (uint256 level; level < 2; ++level) {
                bytes32[] memory altered = _pathFor(i);
                altered[level] ^= bytes32(uint256(1) << 255);
                _expectInvalid(i, leaf, altered);
            }
            bytes32[] memory truncated = new bytes32[](1);
            truncated[0] = _pathFor(i)[0];
            _expectInvalid(i, leaf, truncated);
            truncated[0] = _pathFor(i)[1];
            _expectInvalid(i, leaf, truncated);
            bytes32[] memory reversed = new bytes32[](2);
            reversed[0] = _pathFor(i)[1];
            reversed[1] = _pathFor(i)[0];
            _expectInvalid(i, leaf, reversed);

            assert(drop.verifyLeaf(leaf, _pathFor(i)));
            vm.prank(BOB);
            drop.claim(i, leaf, _pathFor(i));
            (address claimant, bytes32 stored, uint64 claimedAt) = drop.claimRecord(i);
            assert(drop.isClaimed(i) && claimant == BOB && stored == leaf && claimedAt == timestamp);
        }
    }

    function testEveryLeafPathAtUnlockRejectsNearMissesThenClaims() public {
        _checkEveryLeafAt(OPEN);
    }

    function testEveryLeafPathAtLastSecondRejectsNearMissesThenClaims() public {
        _checkEveryLeafAt(CLOSE - 1);
    }

    /// @dev Hand-chosen words pin both orders of the sorted pair at both levels.
    function testSortedPairsAcceptSiblingOnEitherSide() public {
        bytes32 low = bytes32(uint256(1));
        bytes32 high = bytes32(type(uint256).max);
        bytes32 pair = keccak256(abi.encodePacked(low, high));
        vm.warp(OPEN);

        bytes32[] memory proof = new bytes32[](2);
        proof[1] = high;
        drop = _deployWithRoot(keccak256(abi.encodePacked(pair, high)));
        proof[0] = high;
        drop.claim(0, low, proof);
        proof[0] = low;
        drop.claim(1, high, proof);

        proof[1] = low;
        drop = _deployWithRoot(keccak256(abi.encodePacked(low, pair)));
        proof[0] = high;
        drop.claim(0, low, proof);
        proof[0] = low;
        drop.claim(1, high, proof);
        assert(drop.isClaimed(0) && drop.isClaimed(1));
    }

    /// @dev Any depth from 1 to 32: the full path claims, and one changed bit anywhere in it does not.
    function testFuzzPathOfAnyDepthClaims(bytes32 leaf, bytes32 seed, uint8 depth, uint8 at, uint8 bit) public {
        bytes32[] memory proof = new bytes32[](1 + depth % 32);
        bytes32 root = leaf;
        for (uint256 i; i < proof.length; ++i) {
            proof[i] = keccak256(abi.encode(seed, i));
            root = _hashPair(root, proof[i]);
        }
        drop = _deployWithRoot(root);
        vm.warp(OPEN);

        bytes32 mask = bytes32(uint256(1) << bit);
        _expectInvalid(depth, leaf ^ mask, proof);
        proof[at % proof.length] ^= mask;
        _expectInvalid(depth, leaf, proof);
        proof[at % proof.length] ^= mask;

        assert(drop.verifyLeaf(leaf, proof));
        vm.prank(BOB);
        drop.claim(depth, leaf, proof);
        (address claimant, bytes32 stored, uint64 claimedAt) = drop.claimRecord(depth);
        assert(drop.isClaimed(depth) && claimant == BOB && stored == leaf && claimedAt == OPEN);
    }

    function testFuzzRejectedProofLeavesIndexAvailable(uint256 index, uint8 bit, bytes32[] memory siblings) public {
        bytes32 changed = _treeRoot() ^ bytes32(uint256(1) << bit);
        bytes32[] memory empty = new bytes32[](0);
        // A path containing the root as a sibling must still be folded all the way to its end.
        if (siblings.length == 0) siblings = new bytes32[](1);
        siblings[index % siblings.length] = _treeRoot();

        vm.warp(OPEN - 1);
        assert(!drop.verifyLeaf(changed, empty));
        assert(!drop.verifyLeaf(_treeRoot(), siblings));

        vm.warp(OPEN);
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        vm.prank(ALICE);
        drop.claim(index, changed, empty);
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        vm.prank(ALICE);
        drop.claim(index, _treeRoot(), siblings);
        assert(!drop.verifyLeaf(changed, siblings));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        vm.prank(ALICE);
        drop.claim(index, changed, siblings);
        _assertRecord(index, address(0), 0);

        vm.warp(CLOSE - 1);
        vm.prank(BOB);
        drop.claim(index, _leaf(), _path());
        vm.expectRevert(TimeLockMerkleDropH16.AlreadyClaimed.selector);
        vm.prank(ALICE);
        drop.claim(index, changed, siblings);

        vm.warp(CLOSE);
        assert(!drop.verifyLeaf(_treeRoot(), siblings));
        assert(drop.verifyLeaf(_leaf(), _path()));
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
        drop.claim(index, _leaf(), _path());
        uint256 mask = uint256(1) << offset;
        assert(uint256(vm.load(address(drop), word)) == mask);
        _assertRecord(other, address(0), 0);

        uint256 neighbor = index ^ 1;
        vm.warp(OPEN + 1);
        vm.prank(BOB);
        drop.claim(neighbor, _leaf(), _path());
        vm.prank(OWNER);
        drop.claim(other, _leaf(), _path());
        assert(uint256(vm.load(address(drop), word)) == (mask | (uint256(1) << (offset ^ 1))));
        assert(uint256(vm.load(address(drop), _bitmapSlot(other))) == mask);
        _assertRecord(index, ALICE, OPEN);
        _assertRecord(neighbor, BOB, OPEN + 1);
        _assertRecord(other, OWNER, OPEN + 1);
        _assertRecord(other ^ 1, address(0), 0);
    }
}

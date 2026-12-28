// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimeLockMerkleDropH16} from "../src/TimeLockMerkleDropH16.sol";
import {DropTestBase} from "./DropTestBase.sol";

contract ClaimsTest is DropTestBase {
    event DropClaimed(
        uint8 indexed dropHour, uint256 indexed index, address indexed claimant, bytes32 leaf, uint64 claimedAt
    );

    function testLaunchParametersAndEmptyRecord() public {
        assert(drop.MERKLE_ROOT() == _treeRoot());
        drop = new TimeLockMerkleDropH16();
        assert(drop.DROP_HOUR() == 16);
        assert(drop.UNLOCK_AT() == OPEN);
        assert(drop.EXPIRES_AT() == CLOSE);
        assert(drop.EXPIRES_AT() - drop.UNLOCK_AT() == 1 days);
        assert(drop.MERKLE_ROOT() == ROOT);
        assert(drop.owner() == OWNER);
        assert(keccak256(bytes(drop.symbol())) == keccak256("TLMD16"));
        assert(drop.totalSupply() == 0);
        _assertRecord(0, address(0), 0);
    }

    function testFuzzDeploymentHasNoTimestampRequirement(uint64 timestamp) public {
        vm.warp(timestamp);
        TimeLockMerkleDropH16 deployed = new TimeLockMerkleDropH16();
        assert(deployed.owner() == OWNER);
        assert(deployed.isWindowOpen() == (timestamp >= OPEN && timestamp < CLOSE));
    }

    function testDeploymentAtUnlockAndExpiry() public {
        vm.warp(OPEN);
        TimeLockMerkleDropH16 during = new TimeLockMerkleDropH16();
        assert(during.isWindowOpen());
        vm.warp(CLOSE);
        TimeLockMerkleDropH16 expired = new TimeLockMerkleDropH16();
        assert(!expired.isWindowOpen());
    }

    function testOneSecondBeforeUnlockRevertsEvenWithValidProof() public {
        vm.warp(OPEN - 1);
        assert(!drop.isWindowOpen());
        assert(drop.verifyLeaf(_leaf(), _path()));
        vm.expectRevert(TimeLockMerkleDropH16.NotYetUnlocked.selector);
        drop.claim(0, _leaf(), _path());
        vm.expectRevert(TimeLockMerkleDropH16.NotYetUnlocked.selector);
        drop.claim(0, bytes32(0), new bytes32[](0));
        _assertRecord(0, address(0), 0);
    }

    function _checkClaim(uint64 timestamp, uint256 index, address caller) private {
        vm.warp(timestamp);
        assert(drop.isWindowOpen());
        _assertRecord(index, address(0), 0);
        vm.expectEmit(true, true, true, true, address(drop));
        emit DropClaimed(16, index, caller, _leaf(), timestamp);
        vm.prank(caller);
        drop.claim(index, _leaf(), _path());
        _assertRecord(index, caller, timestamp);
        assert(drop.totalSupply() == 0);
    }

    function testClaimAtUnlock() public {
        _checkClaim(OPEN, 0, ALICE);
    }

    function testClaimAtLastSecond() public {
        _checkClaim(CLOSE - 1, type(uint256).max, BOB);
    }

    function testDuplicateHasPriorityOverBadProofAndPreservesFirstRecord() public {
        _checkClaim(OPEN, 7, ALICE);
        vm.warp(OPEN + 1);
        vm.expectRevert(TimeLockMerkleDropH16.AlreadyClaimed.selector);
        vm.prank(ALICE);
        drop.claim(7, _leaf(), _path());
        vm.expectRevert(TimeLockMerkleDropH16.AlreadyClaimed.selector);
        vm.prank(BOB);
        drop.claim(7, bytes32(0), new bytes32[](0));
        _assertRecord(7, ALICE, OPEN);
    }

    function testExpiryTakesPriorityOverDuplicateAndBadProof() public {
        _checkClaim(CLOSE - 1, 1, ALICE);
        vm.warp(CLOSE);
        assert(!drop.isWindowOpen());
        assert(drop.verifyLeaf(_leaf(), _path()));
        vm.expectRevert(TimeLockMerkleDropH16.DropExpired.selector);
        drop.claim(2, _leaf(), _path());
        vm.expectRevert(TimeLockMerkleDropH16.DropExpired.selector);
        drop.claim(1, bytes32(0), new bytes32[](0));
        _assertRecord(1, ALICE, CLOSE - 1);
        _assertRecord(2, address(0), 0);
    }

    function testInvalidLeafAndExtraSiblingLeaveIndexAvailable() public {
        vm.warp(OPEN);
        bytes32 wrongLeaf = _leaf() ^ bytes32(uint256(1));
        assert(!drop.verifyLeaf(wrongLeaf, _path()));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        drop.claim(16, wrongLeaf, _path());

        bytes32[] memory altered = _path();
        altered[1] ^= bytes32(uint256(1));
        assert(!drop.verifyLeaf(_leaf(), altered));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        drop.claim(16, _leaf(), altered);

        bytes32[] memory extra = new bytes32[](3);
        extra[0] = _path()[0];
        extra[1] = _path()[1];
        extra[2] = keccak256("extra sibling");
        assert(!drop.verifyLeaf(_leaf(), extra));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        drop.claim(16, _leaf(), extra);
        _checkClaim(OPEN + 1, 16, ALICE);
    }

    function testEveryLeafOfTheTreeClaimsWithItsPath() public {
        vm.warp(OPEN);
        for (uint256 i = 0; i < 4; ++i) {
            address caller = address(uint160(0x1000 + i));
            assert(drop.verifyLeaf(_leafAt(i), _pathFor(i)));
            vm.prank(caller);
            drop.claim(i, _leafAt(i), _pathFor(i));
            (address claimant, bytes32 leaf, uint64 claimedAt) = drop.claimRecord(i);
            assert(claimant == caller && leaf == _leafAt(i) && claimedAt == OPEN);
        }
    }

    /// @dev Review finding b4d0fd28: the public root with an empty proof must not claim.
    function testLaunchRootWithEmptyProofIsRejected() public {
        TimeLockMerkleDropH16 launch = new TimeLockMerkleDropH16();
        vm.warp(OPEN);
        // verifyLeaf keeps the specified OpenZeppelin predicate; claim() refuses the degenerate input.
        assert(launch.verifyLeaf(ROOT, new bytes32[](0)));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        vm.prank(address(0xBAD));
        launch.claim(0, ROOT, new bytes32[](0));
        assert(!launch.isClaimed(0));

        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        drop.claim(0, _treeRoot(), new bytes32[](0));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        drop.claim(0, _leaf(), new bytes32[](0));
        _assertRecord(0, address(0), 0);
    }

    function testFuzzEmptyProofNeverClaims(uint256 index, bytes32 leaf, uint32 secondsIn) public {
        vm.warp(OPEN + (secondsIn % 1 days));
        vm.expectRevert(TimeLockMerkleDropH16.InvalidProof.selector);
        drop.claim(index, leaf, new bytes32[](0));
        assert(!drop.isClaimed(index));
    }

    function testSameProofAcrossBitmapBoundaryAndDifferentCallers() public {
        _checkClaim(OPEN, 255, ALICE);
        _checkClaim(OPEN + 1, 256, BOB);
        _assertRecord(254, address(0), 0);
        _assertRecord(255, ALICE, OPEN);
        _assertRecord(257, address(0), 0);
    }

    function testFuzzOpenWindowBitmapIsolation(uint256 index, uint32 secondsIn, address caller) public {
        uint64 timestamp = OPEN + (secondsIn % 1 days);
        _checkClaim(timestamp, index, caller);
        // Change one bit of the offset, then one bit of the bucket number.
        _checkClaim(timestamp, index ^ 1, BOB);
        _checkClaim(timestamp, index ^ 256, ALICE);
        _assertRecord(index, caller, timestamp);
        _assertRecord(index ^ 1, BOB, timestamp);
        _assertRecord(index ^ 257, address(0), 0);
        vm.expectRevert(TimeLockMerkleDropH16.AlreadyClaimed.selector);
        drop.claim(index, _leaf(), _path());
    }

    function testFuzzOutsideWindow(uint64 secondsOut, uint256 index) public {
        vm.warp(secondsOut % OPEN);
        assert(!drop.isWindowOpen());
        vm.expectRevert(TimeLockMerkleDropH16.NotYetUnlocked.selector);
        drop.claim(index, _leaf(), _path());
        vm.warp(uint256(CLOSE) + secondsOut);
        assert(!drop.isWindowOpen());
        vm.expectRevert(TimeLockMerkleDropH16.DropExpired.selector);
        drop.claim(index, _leaf(), _path());
        _assertRecord(index, address(0), 0);
    }
}

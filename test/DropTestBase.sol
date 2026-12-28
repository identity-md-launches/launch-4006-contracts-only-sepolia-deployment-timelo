// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimeLockMerkleDropH16} from "../src/TimeLockMerkleDropH16.sol";

interface Vm {
    struct Log {
        bytes32[] topics;
        bytes data;
        address emitter;
    }

    function warp(uint256 newTimestamp) external;
    function getBlockTimestamp() external view returns (uint256);
    function deal(address account, uint256 balance) external;
    function etch(address target, bytes calldata code) external;
    function prank(address sender) external;
    function prank(address sender, address origin) external;
    function expectRevert(bytes4 selector) external;
    function expectEmit(bool topic1, bool topic2, bool topic3, bool data, address emitter) external;
    function snapshotState() external returns (uint256);
    function revertToState(uint256 snapshotId) external returns (bool);
    function revertToStateAndDelete(uint256 snapshotId) external returns (bool);
    function recordLogs() external;
    function getRecordedLogs() external returns (Log[] memory);
    function record() external;
    function accesses(address target) external returns (bytes32[] memory reads, bytes32[] memory writes);
    function load(address target, bytes32 slot) external view returns (bytes32);
}

abstract contract DropFixture {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address internal constant OWNER = 0x293a101C65A367263141E0F354f1c6fCD190CEf3;
    address internal constant ALICE = address(0xA11CE);
    address payable internal constant BOB = payable(address(0xB0B));
    uint64 internal constant OPEN = 1798707600;
    uint64 internal constant CLOSE = 1798794000;
    bytes32 internal constant ROOT = 0x05eb6cadd39c90a55c030f3a1026ed500c93b7bf2146f0ed56d5f678427ce825;

    TimeLockMerkleDropH16 internal drop;

    // Synthetic four-leaf tree. The brief gives only the launch root, so success paths run on a
    // copy of the shipped creation code whose root literal is replaced by this tree's root.
    function _leafAt(uint256 i) internal pure returns (bytes32) {
        return keccak256(bytes.concat(keccak256(abi.encode(i, address(uint160(0x1000 + i))))));
    }

    function _hashPair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a < b ? keccak256(abi.encode(a, b)) : keccak256(abi.encode(b, a));
    }

    function _treeRoot() internal pure returns (bytes32) {
        return _hashPair(_hashPair(_leafAt(0), _leafAt(1)), _hashPair(_leafAt(2), _leafAt(3)));
    }

    /// @dev Sibling path for leaf i (0..3) in the synthetic tree.
    function _pathFor(uint256 i) internal pure returns (bytes32[] memory proof) {
        proof = new bytes32[](2);
        proof[0] = _leafAt(i ^ 1);
        proof[1] = i < 2 ? _hashPair(_leafAt(2), _leafAt(3)) : _hashPair(_leafAt(0), _leafAt(1));
    }

    function _leaf() internal pure returns (bytes32) {
        return _leafAt(0);
    }

    function _path() internal pure returns (bytes32[] memory) {
        return _pathFor(0);
    }

    /// @dev Deploys the shipped creation code with every MERKLE_ROOT literal replaced by `newRoot`.
    function _deployWithRoot(bytes32 newRoot) internal returns (TimeLockMerkleDropH16 deployed) {
        bytes memory code = type(TimeLockMerkleDropH16).creationCode;
        uint256 replaced;
        for (uint256 i = 0; i + 32 <= code.length; ++i) {
            bytes32 word;
            assembly {
                word := mload(add(add(code, 32), i))
            }
            if (word == ROOT) {
                assembly {
                    mstore(add(add(code, 32), i), newRoot)
                }
                ++replaced;
                i += 31;
            }
        }
        require(replaced > 0, "root literal not found");
        address addr;
        assembly {
            addr := create(0, add(code, 32), mload(code))
        }
        require(addr != address(0), "patched deploy failed");
        deployed = TimeLockMerkleDropH16(payable(addr));
        require(deployed.MERKLE_ROOT() == newRoot, "root not substituted");
    }

    function _deposit(uint256 amount) internal {
        vm.deal(address(this), amount);
        (bool ok,) = address(drop).call{value: amount}("");
        require(ok, "ETH deposit failed");
    }
}

abstract contract DropTestBase is DropFixture {
    function setUp() public virtual {
        drop = _deployWithRoot(_treeRoot());
    }

    function _assertRecord(uint256 index, address account, uint64 when) internal view {
        (address claimant, bytes32 leaf, uint64 claimedAt) = drop.claimRecord(index);
        assert(drop.isClaimed(index) == (when != 0));
        assert(claimant == account);
        assert(leaf == (when == 0 ? bytes32(0) : _leaf()));
        assert(claimedAt == when);
    }
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimeLockMerkleDropH16} from "../src/TimeLockMerkleDropH16.sol";

interface Vm {
    function warp(uint256 newTimestamp) external;
    function deal(address account, uint256 balance) external;
    function etch(address target, bytes calldata code) external;
    function prank(address sender) external;
    function expectRevert(bytes4 selector) external;
    function expectEmit(bool topic1, bool topic2, bool topic3, bool data, address emitter) external;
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

    function _deposit(uint256 amount) internal {
        vm.deal(address(this), amount);
        (bool ok,) = address(drop).call{value: amount}("");
        require(ok, "ETH deposit failed");
    }
}

abstract contract DropTestBase is DropFixture {
    function setUp() public virtual {
        drop = new TimeLockMerkleDropH16();
    }

    function _assertRecord(uint256 index, address account, uint64 when) internal view {
        (address claimant, bytes32 leaf, uint64 claimedAt) = drop.claimRecord(index);
        assert(drop.isClaimed(index) == (when != 0));
        assert(claimant == account);
        assert(leaf == (when == 0 ? bytes32(0) : ROOT));
        assert(claimedAt == when);
    }
}

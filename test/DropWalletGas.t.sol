// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {WalletGas} from "./WalletGas.sol";

contract SweepReceiver {
    uint256 public received;
    event Received(address indexed sender, uint256 amount);

    receive() external payable {
        received += msg.value;
        emit Received(msg.sender, msg.value);
        // A deposit during the callback belongs to the next sweep.
        (bool sent,) = msg.sender.call{value: 1 wei}("");
        require(sent, "returning one wei failed");
    }
}

contract DropWalletGasTest is WalletGas {
    function testWalletGasForFirstClaimAndPopulatedBitmapWord() public {
        vm.warp(OPEN);
        bytes32[] memory proof = _path();
        assertSameAtWalletGas(ALICE, address(drop), abi.encodeCall(drop.claim, (0, _leaf(), proof)));
        _assertRecord(0, address(0), 0);

        vm.prank(ALICE);
        drop.claim(0, _leaf(), proof);
        vm.warp(CLOSE - 1);
        assertSameAtWalletGas(BOB, address(drop), abi.encodeCall(drop.claim, (255, _leaf(), proof)));
        _assertRecord(0, ALICE, OPEN);
        _assertRecord(255, address(0), 0);
    }

    function testWalletGasForDepositAndSweepToAccount() public {
        vm.deal(ALICE, 1 wei);
        assertSameAtWalletGas(ALICE, address(drop), 1 wei, "");
        assert(ALICE.balance == 1 wei && address(drop).balance == 0);

        vm.prank(ALICE);
        (bool sent,) = address(drop).call{value: 1 wei}("");
        assert(sent && ALICE.balance == 0);
        vm.warp(CLOSE);
        assertSameAtWalletGas(OWNER, address(drop), abi.encodeCall(drop.sweepAfterExpiry, (BOB)));
        assert(address(drop).balance == 1 wei && BOB.balance == 0);
    }

    function testWalletGasForSweepWithStorageWritingRecipient() public {
        SweepReceiver recipient = new SweepReceiver();
        address payable to = payable(address(recipient));
        _deposit(2 ether);
        vm.warp(CLOSE);
        // Both the vault's Swept and the receiver's Received must survive at the lowest passing gas.
        bytes memory data = abi.encodeCall(drop.sweepAfterExpiry, (to));
        assertSameAtWalletGas(OWNER, address(drop), data);
        assert(recipient.received() == 0 && address(drop).balance == 2 ether);

        vm.prank(OWNER);
        drop.sweepAfterExpiry(to);
        assert(recipient.received() == 2 ether && to.balance == 2 ether - 1 wei);
        assert(address(drop).balance == 1 wei);
        vm.prank(OWNER);
        drop.sweepAfterExpiry(BOB);
        assert(BOB.balance == 1 wei && address(drop).balance == 0);
        assertSameAtWalletGas(OWNER, address(drop), data);
    }
}

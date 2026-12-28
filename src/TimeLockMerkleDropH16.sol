// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {MerkleProof} from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
import {BitMaps} from "@openzeppelin/contracts/utils/structs/BitMaps.sol";

/// @notice Hour 16 of the cee.wtf #simsanta drop. Claims only record participation.
contract TimeLockMerkleDropH16 is ReentrancyGuard {
    using BitMaps for BitMaps.BitMap;

    uint8 public constant DROP_HOUR = 16;
    uint64 public constant UNLOCK_AT = 1_798_707_600;
    uint64 public constant EXPIRES_AT = 1_798_794_000;
    bytes32 public constant MERKLE_ROOT = 0x05eb6cadd39c90a55c030f3a1026ed500c93b7bf2146f0ed56d5f678427ce825;

    // The launch owner is fixed independently of the factory that creates this vault.
    address public constant owner = 0x293a101C65A367263141E0F354f1c6fCD190CEf3;
    string public constant symbol = "TLMD16";
    uint256 public constant totalSupply = 0;

    struct Record {
        address claimant;
        uint64 claimedAt;
        bytes32 leaf;
    }

    BitMaps.BitMap private _claimed;
    mapping(uint256 index => Record) private _records;

    error NotYetUnlocked();
    error DropExpired();
    error AlreadyClaimed();
    error InvalidProof();
    error NotOwner();
    error NotYetExpired();
    error InvalidRecipient();
    error SweepFailed();

    event DropClaimed(
        uint8 indexed dropHour, uint256 indexed index, address indexed claimant, bytes32 leaf, uint64 claimedAt
    );
    event Swept(address indexed to, uint256 amount);

    /// @notice Optional ETH stays in the vault until the owner sweeps it after expiry.
    receive() external payable {}

    function isWindowOpen() external view returns (bool) {
        return block.timestamp >= UNLOCK_AT && block.timestamp < EXPIRES_AT;
    }

    function isClaimed(uint256 index) external view returns (bool) {
        return _claimed.get(index);
    }

    function claimRecord(uint256 index) external view returns (address claimant, bytes32 leaf, uint64 claimedAt) {
        Record storage record = _records[index];
        return (record.claimant, record.leaf, record.claimedAt);
    }

    /// @notice Checks the supplied hash at any time. The root itself passes with an empty proof.
    function verifyLeaf(bytes32 leaf, bytes32[] calldata proof) public pure returns (bool) {
        return MerkleProof.verify(proof, MERKLE_ROOT, leaf);
    }

    /// @notice Records the first successful caller per index. The proof binds neither caller nor index.
    /// @dev An empty proof is refused: it would accept the public MERKLE_ROOT itself as a leaf.
    function claim(uint256 index, bytes32 leaf, bytes32[] calldata proof) external {
        if (block.timestamp < UNLOCK_AT) revert NotYetUnlocked();
        if (block.timestamp >= EXPIRES_AT) revert DropExpired();
        if (_claimed.get(index)) revert AlreadyClaimed();
        if (proof.length == 0 || !verifyLeaf(leaf, proof)) revert InvalidProof();

        // EXPIRES_AT bounds all successful claim times to uint64.
        uint64 claimedAt = uint64(block.timestamp);
        _claimed.set(index);
        _records[index] = Record(msg.sender, claimedAt, leaf);
        emit DropClaimed(DROP_HOUR, index, msg.sender, leaf, claimedAt);
    }

    /// @notice Sends the entire available balance. Later deposits can be swept again.
    function sweepAfterExpiry(address payable to) external nonReentrant {
        if (msg.sender != owner) revert NotOwner();
        if (block.timestamp < EXPIRES_AT) revert NotYetExpired();
        if (to == address(0) || to == address(this)) revert InvalidRecipient();

        uint256 amount = address(this).balance;
        if (amount > 0) {
            emit Swept(to, amount);
            (bool sent,) = to.call{value: amount}("");
            if (!sent) revert SweepFailed();
        }
    }
}

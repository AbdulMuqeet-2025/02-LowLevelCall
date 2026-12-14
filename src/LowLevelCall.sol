// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract LowLevelCall {
    address public immutable owner;
    uint256 private locked = 1;

    error NotOwner();
    error ZeroAddress();
    error ReentrantCall();
    error InsufficientBalance(uint256 available, uint256 required);
    error CallFailed(address target, bytes returnData);

    event CallExecuted(address indexed target, uint256 value, bytes data, bytes returnData);

    event EtherReceived(address indexed sender, uint256 amount);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier nonReentrant() {
        if (locked != 1) revert ReentrantCall();
        locked = 2;
        _;
        locked = 1;
    }

    constructor() {
        owner = msg.sender;
    }

    receive() external payable {
        emit EtherReceived(msg.sender, msg.value);
    }

    function execute(address target, uint256 value, bytes calldata data)
        external
        nonReentrant
        onlyOwner
        returns (bytes memory returnData)
    {
        if (target == address(0)) revert ZeroAddress();

        uint256 available = address(this).balance;
        if (available < value) {
            revert InsufficientBalance(available, value);
        }

        bool success;
        (success, returnData) = target.call{value: value}(data);

        if (!success) {
            revert CallFailed(target, returnData);
        }

        emit CallExecuted(target, value, data, returnData);
    }

    function getBalance() external view returns (uint256) {
        return address(this).balance;
    }
}

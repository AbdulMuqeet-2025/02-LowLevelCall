// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {LowLevelCall} from "../src/LowLevelCall.sol";

contract MockTarget {
    uint256 public storedValue;

    function setValue(uint256 value) external returns (uint256) {
        storedValue = value;
        return value;
    }

    function fail() external pure {
        revert("Target failed");
    }

    receive() external payable {}
}

contract LowLevelCallTest is Test {
    LowLevelCall public executor;
    MockTarget public target;

    address public owner = address(this);
    address public nonOwner = address(0xBEEF);

    function setUp() public {
        executor = new LowLevelCall();
        target = new MockTarget();

        vm.deal(address(this), 100 ether);
    }

    function fundExecutor(uint256 amount) internal {
        (bool success,) = address(executor).call{value: amount}("");
        assertTrue(success);
    }

    function test_ConstructorSetsOwner() public view {
        assertEq(executor.owner(), owner);
    }

    function test_ReceiveEther() public {
        fundExecutor(2 ether);

        assertEq(executor.getBalance(), 2 ether);
    }

    function test_ExecuteContractCall() public {
        bytes memory data = abi.encodeCall(target.setValue, (100));

        bytes memory result = executor.execute(address(target), 0, data);

        assertEq(target.storedValue(), 100);
        assertEq(abi.decode(result, (uint256)), 100);
    }

    function test_ExecuteEtherTransfer() public {
        fundExecutor(2 ether);

        uint256 recipientBalanceBefore = address(target).balance;

        executor.execute(address(target), 1 ether, "");

        assertEq(address(target).balance, recipientBalanceBefore + 1 ether);
        assertEq(executor.getBalance(), 1 ether);
    }

    function test_RevertWhen_NonOwnerExecutes() public {
        vm.prank(nonOwner);

        vm.expectRevert(LowLevelCall.NotOwner.selector);
        executor.execute(address(target), 0, "");
    }

    function test_RevertWhen_TargetIsZeroAddress() public {
        vm.expectRevert(LowLevelCall.ZeroAddress.selector);
        executor.execute(address(0), 0, "");
    }

    function test_RevertWhen_InsufficientBalance() public {
        vm.expectRevert(abi.encodeWithSelector(LowLevelCall.InsufficientBalance.selector, 0, 1 ether));

        executor.execute(address(target), 1 ether, "");
    }

    function test_RevertWhen_TargetCallFails() public {
        bytes memory data = abi.encodeCall(target.fail, ());

        vm.expectRevert(
            abi.encodeWithSelector(
                LowLevelCall.CallFailed.selector,
                address(target),
                abi.encodeWithSignature("Error(string)", "Target failed")
            )
        );

        executor.execute(address(target), 0, data);
    }

    function testFuzz_ExecuteEtherTransfer(uint96 rawAmount) public {
        uint256 amount = bound(uint256(rawAmount), 0, 10 ether);

        fundExecutor(10 ether);

        executor.execute(address(target), amount, "");

        assertEq(address(target).balance, amount);
        assertEq(executor.getBalance(), 10 ether - amount);
    }
}

contract RejectEther {
    receive() external payable {
        revert("Ether rejected");
    }
}

contract LowLevelCallSecurityTest is Test {
    LowLevelCall executor;
    MockTarget target;

    function setUp() public {
        executor = new LowLevelCall();
        target = new MockTarget();
        vm.deal(address(this), 10 ether);
    }

    function test_RevertWhen_RecipientRejectsEther() public {
        RejectEther rejector = new RejectEther();
        (bool funded,) = address(executor).call{value: 1 ether}("");
        assertTrue(funded);

        vm.expectRevert();
        executor.execute(address(rejector), 1 ether, "");
    }

    function test_FailedCallDoesNotLoseEther() public {
        (bool funded,) = address(executor).call{value: 1 ether}("");
        assertTrue(funded);

        RejectEther rejector = new RejectEther();

        vm.expectRevert();
        executor.execute(address(rejector), 1 ether, "");

        assertEq(address(executor).balance, 1 ether);
    }

    function test_ExecuteZeroValueCall() public {
        bytes memory data = abi.encodeCall(target.setValue, (42));

        executor.execute(address(target), 0, data);

        assertEq(target.storedValue(), 42);
    }

    function test_ReentrancyIsBlocked() public {
        ReentrancyAttacker attacker = new ReentrancyAttacker();

        attacker.startAttack();

        assertTrue(attacker.reentrancyBlocked());
        assertEq(attacker.reentrancyError(), LowLevelCall.ReentrantCall.selector);
        assertEq(attacker.attackCount(), 1);
        assertTrue(attacker.executor().owner() == address(attacker));
        assertTrue(attacker.outerCallSucceeded());
    }
}

contract ReentrancyAttacker {
    LowLevelCall public executor;
    bool public reentrancyBlocked;
    bytes4 public reentrancyError;
    uint256 public attackCount;
    bool public outerCallSucceeded;

    constructor() {
        executor = new LowLevelCall();
    }

    function startAttack() external {
        bytes memory returnData = executor.execute(address(this), 0, abi.encodeCall(ReentrancyAttacker.attack, ()));
        outerCallSucceeded = returnData.length == 0;
    }

    function attack() external {
        attackCount++;

        (bool success, bytes memory returnData) =
            address(executor).call(abi.encodeCall(LowLevelCall.execute, (address(this), 0, "")));

        reentrancyBlocked = !success;
        if (!success && returnData.length >= 4) {
            bytes4 errorSelector;
            assembly {
                errorSelector := mload(add(returnData, 32))
            }
            reentrancyError = errorSelector;
        }
    }
}

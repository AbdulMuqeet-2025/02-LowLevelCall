// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {LowLevelCall} from "../src/LowLevelCall.sol";

contract DeployLowLevelCall is Script {
    function run() external returns (LowLevelCall executor) {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(deployerPrivateKey);
        executor = new LowLevelCall();
        vm.stopBroadcast();
    }
}

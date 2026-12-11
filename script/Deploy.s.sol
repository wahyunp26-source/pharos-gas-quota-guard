// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {GasQuotaGuard} from "../src/GasQuotaGuard.sol";
import {DemoApp} from "../src/DemoApp.sol";

/// Deploy GasQuotaGuard + DemoApp to Pharos Atlantic Testnet (688689),
/// allowlist DemoApp.checkIn, fund the sponsor pool.
/// Usage: PRIVATE_KEY=0x... forge script script/Deploy.s.sol --rpc-url atlantic --broadcast
contract Deploy is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        // Testnet PHRS is scarce (faucet drips 0.001/claim), so the demo
        // policy uses tiny caps: 0.00001 PHRS covered per call, 0.0001 budget.
        uint256 fundWei = vm.envOr("FUND_WEI", uint256(0.00003 ether));
        vm.startBroadcast(pk);
        DemoApp app = new DemoApp();
        GasQuotaGuard guard = new GasQuotaGuard(
            GasQuotaGuard.Policy({quotaPerWindow: 3, windowSeconds: 1 days, perCallCapWei: 0.00001 ether, totalBudgetWei: 0.0001 ether})
        );
        guard.setAllowedCall(address(app), DemoApp.checkIn.selector, true);
        guard.fund{value: fundWei}();
        vm.stopBroadcast();
        console.log("DemoApp:", address(app));
        console.log("GasQuotaGuard:", address(guard));
        console.log("Pool funded (wei):", fundWei);
    }
}

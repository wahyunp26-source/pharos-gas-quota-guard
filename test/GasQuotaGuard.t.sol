// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {GasQuotaGuard} from "../src/GasQuotaGuard.sol";
import {DemoApp} from "../src/DemoApp.sol";

contract GasQuotaGuardTest is Test {
    GasQuotaGuard guard;
    DemoApp app;
    address sponsor = address(this);
    address user = address(0xB0B);
    address user2 = address(0xCAFE);
    address relayer = address(0x1234);
    uint256 constant COST = 0.001 ether;

    function setUp() public {
        relayer = address(0x1234);
        app = new DemoApp();
        guard = new GasQuotaGuard(
            GasQuotaGuard.Policy({quotaPerWindow: 3, windowSeconds: 1 days, perCallCapWei: 0.01 ether, totalBudgetWei: 0.05 ether})
        );
        guard.setAllowedCall(address(app), DemoApp.checkIn.selector, true);
        vm.deal(address(this), 10 ether);
        guard.fund{value: 1 ether}();
    }

    function _call(address u, uint256 cost) internal {
        vm.prank(relayer);
        guard.sponsoredExecute(u, address(app), abi.encodeCall(DemoApp.checkIn, ()), cost);
    }

    /// Boundary test A (the challenge example): quota 3, send 5 -> 3 ok, 2 revert.
    function test_Boundary_Quota3_Send5() public {
        _call(user, COST);
        _call(user, COST);
        _call(user, COST);
        assertEq(guard.remainingQuota(user), 0);
        vm.expectRevert(abi.encodeWithSelector(GasQuotaGuard.QuotaExceeded.selector, user, 3, 3));
        _call(user, COST);
        vm.expectRevert(abi.encodeWithSelector(GasQuotaGuard.QuotaExceeded.selector, user, 3, 3));
        _call(user, COST);
        assertEq(guard.totalSponsoredCalls(), 3);
        assertEq(guard.totalSpentWei(), 3 * COST);
        // a different user still has their own quota (no cross-user drain)
        _call(user2, COST);
        assertEq(guard.remainingQuota(user2), 2);
    }

    /// Boundary test B: window resets quota.
    function test_Boundary_WindowReset() public {
        _call(user, COST);
        _call(user, COST);
        _call(user, COST);
        vm.expectRevert();
        _call(user, COST);
        vm.warp(block.timestamp + 1 days + 1);
        assertEq(guard.remainingQuota(user), 3);
        _call(user, COST); // succeeds again in the new window
    }

    /// Boundary test C: per-call cap + total budget cap.
    function test_Boundary_Caps() public {
        vm.expectRevert(abi.encodeWithSelector(GasQuotaGuard.PerCallCapExceeded.selector, 0.02 ether, 0.01 ether));
        _call(user, 0.02 ether);
        // exactly at per-call cap passes
        _call(user, 0.01 ether);
        // shrink total budget below spent+next -> budget revert
        guard.setPolicy(
            GasQuotaGuard.Policy({quotaPerWindow: 3, windowSeconds: 1 days, perCallCapWei: 0.01 ether, totalBudgetWei: 0.015 ether})
        );
        vm.expectRevert(abi.encodeWithSelector(GasQuotaGuard.BudgetExceeded.selector, 0.02 ether, 0.015 ether));
        _call(user, 0.01 ether);
    }

    function test_AllowlistBlocksOtherSelectors() public {
        vm.prank(relayer);
        vm.expectRevert(
            abi.encodeWithSelector(GasQuotaGuard.TargetNotAllowed.selector, address(app), DemoApp.adminOnly.selector)
        );
        guard.sponsoredExecute(user, address(app), abi.encodeCall(DemoApp.adminOnly, ()), COST);
    }

    function test_PauseBlocksAll() public {
        guard.setPaused(true);
        vm.expectRevert(GasQuotaGuard.Paused.selector);
        _call(user, COST);
        (bool ok, string memory reason) = guard.check(user, address(app), abi.encodeCall(DemoApp.checkIn, ()), COST);
        assertFalse(ok);
        assertEq(reason, "paused");
    }

    function test_RelayerReimbursed_UserPaysNothing() public {
        uint256 before = relayer.balance;
        _call(user, COST);
        assertEq(relayer.balance, before + COST);
        assertEq(user.balance, 0);
    }

    function test_OnlyOwnerAdmin() public {
        vm.prank(user);
        vm.expectRevert(GasQuotaGuard.NotOwner.selector);
        guard.setPaused(true);
    }

    function test_CheckPreflight() public view {
        (bool ok,) = guard.check(user, address(app), abi.encodeCall(DemoApp.checkIn, ()), COST);
        assertTrue(ok);
        (bool ok2, string memory r2) = guard.check(user, address(app), abi.encodeCall(DemoApp.adminOnly, ()), COST);
        assertFalse(ok2);
        assertEq(r2, "target/selector not allowlisted");
    }

    function testFuzz_QuotaNeverExceeded(uint8 attempts) public {
        uint256 okCount;
        for (uint256 i = 0; i < attempts; i++) {
            vm.prank(relayer);
            try guard.sponsoredExecute(user, address(app), abi.encodeCall(DemoApp.checkIn, ()), COST) {
                okCount++;
            } catch {}
        }
        assertLe(okCount, 3);
        assertEq(guard.totalSponsoredCalls(), okCount);
    }
}

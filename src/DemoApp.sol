// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title DemoApp — a trivial "gasless app" action users perform via sponsorship.
/// @notice Stands in for any dApp call (mint, vote, claim, check-in) that a
///         sponsor pays gas for. `checkIn` is the allowlisted selector in the
///         boundary tests; `adminOnly` is deliberately NOT allowlisted.
contract DemoApp {
    mapping(address => uint256) public checkIns;
    uint256 public totalCheckIns;
    event CheckedIn(address indexed caller, uint256 count);

    function checkIn() external returns (uint256 count) {
        count = ++checkIns[msg.sender];
        totalCheckIns += 1;
        emit CheckedIn(msg.sender, count);
    }

    function adminOnly() external pure returns (string memory) {
        return "not sponsored";
    }
}

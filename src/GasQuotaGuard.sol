// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title GasQuotaGuard — Quota & Abuse Protection for gasless sponsorship on Pharos
/// @notice A sponsor funds a PHRS pool and defines a policy: per-user call quota
///         per time window, a per-call gas-budget cap (in wei of PHRS the sponsor
///         is willing to cover), a total budget cap, and an allowlist of
///         (target, selector) pairs that may be sponsored. A relayer (or the
///         sponsor itself, e.g. via Pharos native sponsored txs) calls
///         `sponsoredExecute` on behalf of a user; the guard enforces every
///         limit on-chain BEFORE executing, so a drained/abused sponsorship is
///         impossible beyond the configured caps — the 4th call against a
///         quota of 3 reverts, provably, with a tx hash.
/// @dev Track 2 (Quota & Abuse Protection System), Build Gasless on Pharos.
///      No external dependencies; reentrancy-safe via checks-effects-interactions
///      plus a simple lock.
contract GasQuotaGuard {
    // ---------- errors ----------
    error NotOwner();
    error Paused();
    error QuotaExceeded(address user, uint256 used, uint256 quota);
    error BudgetExceeded(uint256 spent, uint256 cap);
    error PerCallCapExceeded(uint256 cost, uint256 cap);
    error TargetNotAllowed(address target, bytes4 selector);
    error InsufficientPool(uint256 pool, uint256 cost);
    error ZeroAddress();
    error BadPolicy();
    error CallFailed(bytes reason);
    error Reentrant();

    // ---------- policy ----------
    struct Policy {
        uint64 quotaPerWindow; // max sponsored calls per user per window
        uint64 windowSeconds; // rolling window length
        uint256 perCallCapWei; // max PHRS (wei) covered per call
        uint256 totalBudgetWei; // max PHRS (wei) covered, lifetime
    }

    address public owner;
    bool public paused;
    Policy public policy;
    uint256 public totalSpentWei;
    uint256 public totalSponsoredCalls;

    /// user => windowId => calls used
    mapping(address => mapping(uint256 => uint64)) public usedInWindow;
    /// user => lifetime sponsored calls
    mapping(address => uint64) public lifetimeCalls;
    /// target => selector => allowed (selector 0x00000000 = any selector)
    mapping(address => mapping(bytes4 => bool)) public allowedCall;

    uint256 private _lock = 1;

    // ---------- events ----------
    event PolicyUpdated(uint64 quotaPerWindow, uint64 windowSeconds, uint256 perCallCapWei, uint256 totalBudgetWei);
    event AllowedCallSet(address indexed target, bytes4 indexed selector, bool allowed);
    event Funded(address indexed from, uint256 amountWei, uint256 poolWei);
    event Withdrawn(address indexed to, uint256 amountWei, uint256 poolWei);
    event PausedSet(bool paused);
    event SponsoredCall(
        address indexed user,
        address indexed target,
        bytes4 indexed selector,
        uint256 windowId,
        uint64 usedInWindowAfter,
        uint256 coveredWei,
        uint256 totalSpentWeiAfter
    );
    event SponsorshipRejected(address indexed user, address indexed target, bytes4 selector, string reason);

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier nonReentrant() {
        if (_lock != 1) revert Reentrant();
        _lock = 2;
        _;
        _lock = 1;
    }

    constructor(Policy memory initialPolicy) {
        _validate(initialPolicy);
        owner = msg.sender;
        policy = initialPolicy;
        emit PolicyUpdated(
            initialPolicy.quotaPerWindow, initialPolicy.windowSeconds, initialPolicy.perCallCapWei, initialPolicy.totalBudgetWei
        );
    }

    // ---------- sponsor admin ----------
    function setPolicy(Policy calldata p) external onlyOwner {
        _validate(p);
        policy = p;
        emit PolicyUpdated(p.quotaPerWindow, p.windowSeconds, p.perCallCapWei, p.totalBudgetWei);
    }

    function setAllowedCall(address target, bytes4 selector, bool allowed) external onlyOwner {
        if (target == address(0)) revert ZeroAddress();
        allowedCall[target][selector] = allowed;
        emit AllowedCallSet(target, selector, allowed);
    }

    function setPaused(bool p) external onlyOwner {
        paused = p;
        emit PausedSet(p);
    }

    function fund() external payable {
        emit Funded(msg.sender, msg.value, address(this).balance);
    }

    receive() external payable {
        emit Funded(msg.sender, msg.value, address(this).balance);
    }

    function withdraw(address to, uint256 amountWei) external onlyOwner nonReentrant {
        if (to == address(0)) revert ZeroAddress();
        (bool ok,) = to.call{value: amountWei}("");
        if (!ok) revert CallFailed("");
        emit Withdrawn(to, amountWei, address(this).balance);
    }

    // ---------- views ----------
    function windowId() public view returns (uint256) {
        return block.timestamp / policy.windowSeconds;
    }

    function remainingQuota(address user) public view returns (uint64) {
        uint64 used = usedInWindow[user][windowId()];
        return used >= policy.quotaPerWindow ? 0 : policy.quotaPerWindow - used;
    }

    function remainingBudgetWei() public view returns (uint256) {
        return totalSpentWei >= policy.totalBudgetWei ? 0 : policy.totalBudgetWei - totalSpentWei;
    }

    function poolWei() public view returns (uint256) {
        return address(this).balance;
    }

    function isAllowed(address target, bytes4 selector) public view returns (bool) {
        return allowedCall[target][selector] || allowedCall[target][bytes4(0)];
    }

    /// @notice Pre-flight check a relayer/sponsor UI can call for free (eth_call).
    /// @return ok true if a sponsored call for `user` would pass right now.
    /// @return reason human-readable rejection reason when ok == false.
    function check(address user, address target, bytes calldata data, uint256 coveredWei)
        public
        view
        returns (bool ok, string memory reason)
    {
        if (paused) return (false, "paused");
        bytes4 selector = data.length >= 4 ? bytes4(data[:4]) : bytes4(0);
        if (!isAllowed(target, selector)) return (false, "target/selector not allowlisted");
        if (usedInWindow[user][windowId()] >= policy.quotaPerWindow) return (false, "quota exceeded for window");
        if (coveredWei > policy.perCallCapWei) return (false, "per-call cap exceeded");
        if (totalSpentWei + coveredWei > policy.totalBudgetWei) return (false, "total budget exceeded");
        if (coveredWei > address(this).balance) return (false, "sponsor pool insufficient");
        return (true, "");
    }

    // ---------- core ----------
    /// @notice Execute `data` on `target` as a sponsored call for `user`,
    ///         charging `coveredWei` of PHRS against the sponsor pool/budget.
    ///         Reverts (with a specific error) the moment any limit is hit —
    ///         this revert is the on-chain boundary proof.
    /// @dev `coveredWei` is the sponsor-declared gas cost being covered for
    ///      this call (relayer quotes gasUsed * gasPrice off-chain; the caps
    ///      here bound the worst case regardless of the quote). The covered
    ///      amount is paid to msg.sender (the relayer who fronted the gas),
    ///      making the user truly gasless.
    function sponsoredExecute(address user, address target, bytes calldata data, uint256 coveredWei)
        external
        nonReentrant
        returns (bytes memory result)
    {
        if (user == address(0) || target == address(0)) revert ZeroAddress();
        if (paused) revert Paused();
        bytes4 selector = data.length >= 4 ? bytes4(data[:4]) : bytes4(0);
        if (!isAllowed(target, selector)) revert TargetNotAllowed(target, selector);

        uint256 wid = windowId();
        uint64 used = usedInWindow[user][wid];
        if (used >= policy.quotaPerWindow) revert QuotaExceeded(user, used, policy.quotaPerWindow);
        if (coveredWei > policy.perCallCapWei) revert PerCallCapExceeded(coveredWei, policy.perCallCapWei);
        if (totalSpentWei + coveredWei > policy.totalBudgetWei) {
            revert BudgetExceeded(totalSpentWei + coveredWei, policy.totalBudgetWei);
        }
        if (coveredWei > address(this).balance) revert InsufficientPool(address(this).balance, coveredWei);

        // effects before interaction
        usedInWindow[user][wid] = used + 1;
        lifetimeCalls[user] += 1;
        totalSpentWei += coveredWei;
        totalSponsoredCalls += 1;

        (bool ok, bytes memory ret) = target.call(data);
        if (!ok) revert CallFailed(ret);
        result = ret;

        if (coveredWei > 0) {
            (bool paid,) = msg.sender.call{value: coveredWei}("");
            if (!paid) revert CallFailed("");
        }

        emit SponsoredCall(user, target, selector, wid, used + 1, coveredWei, totalSpentWei);
    }

    function _validate(Policy memory p) private pure {
        if (p.quotaPerWindow == 0 || p.windowSeconds == 0 || p.perCallCapWei == 0 || p.totalBudgetWei == 0) {
            revert BadPolicy();
        }
        if (p.perCallCapWei > p.totalBudgetWei) revert BadPolicy();
    }
}

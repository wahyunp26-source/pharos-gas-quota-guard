# GasQuotaGuard — Quota & Abuse Protection for Gasless Sponsorship on Pharos

**Build Gasless on Pharos: Developer Challenge** · Track 2: Quota & Abuse Protection System
Pharos Atlantic Testnet · Chain ID `688689` · RPC `https://atlantic.dplabs-internal.com` · Explorer https://atlantic.pharosscan.xyz

## Problem
Gas sponsorship is only safe if a sponsor can bound the worst case. Without
on-chain limits, one abusive user (or a buggy relayer) can drain a sponsor's
whole PHRS pool in minutes: unlimited calls, oversized gas quotes, calls to
functions that were never meant to be sponsored.

## Solution
`GasQuotaGuard` is a reusable, dependency-free policy contract a sponsor
deploys once and funds with PHRS. Every sponsored call must pass **all**
checks on-chain before it executes:

| Protection | How |
|---|---|
| Per-user quota | `quotaPerWindow` calls per user per rolling `windowSeconds` window |
| Per-call cap | `perCallCapWei` — max PHRS covered for a single call |
| Total budget cap | `totalBudgetWei` — lifetime sponsor exposure, hard stop |
| Allowlist | only approved `(target, selector)` pairs can be sponsored |
| Pool solvency | covered amount can never exceed the funded pool |
| Kill switch | owner `setPaused(true)` blocks everything instantly |
| Pre-flight | `check(user,target,data,cost)` free `eth_call` for relayer/UI |

The relayer who fronted the gas is reimbursed `coveredWei` from the pool;
the end user pays **0 PHRS** — truly gasless. The same guard also bounds
Pharos native sponsored transactions (type `0x53`): whatever path submits
the tx, the policy decision and its proof live on-chain.

`DemoApp.checkIn()` stands in for any sponsored dApp action (mint / vote /
claim / check-in). `DemoApp.adminOnly()` is deliberately **not** allowlisted.

## Boundary tests (on-chain proof)
- **Test A — quota:** quota = 3, sponsored calls for one user →
  3 succeed on-chain, the 4th **reverts `QuotaExceeded`** (tx hashes below;
  the 5-call variant is covered in `forge test`).
- **Test B — caps/allowlist:** a call above `perCallCapWei` reverts
  `PerCallCapExceeded`; a non-allowlisted selector reverts
  `TargetNotAllowed` (tx hashes below).

### Live deployment (Atlantic Testnet, 11 Dec 2026)
Policy: quota 3 / 1-day window · per-call cap 0.00001 PHRS · total budget
0.0001 PHRS · pool funded 0.00003 PHRS. Explorer: https://atlantic.pharosscan.xyz

| Item | Address / tx |
|---|---|
| GasQuotaGuard | `0xb525396dfa97d5b367b2aa7b2d06986bc7c03db4` |
| DemoApp | `0xc68bf7b3c875893e7c2fb66d585adff2f6e7b8ad` |
| Deploy DemoApp | `0x3a050836389fc02747d2a7283eb2e7431de21b788687c3e326020e7a79a580bc` |
| Deploy GasQuotaGuard | `0xe0b4b3b1dab3a4d9438c472a0cdad50ef28f60fb6f0839079e076eb92cc67af3` |
| setAllowedCall(checkIn) | `0xc9f526451caa247569f812afa5809377fdd982c254615a311561a46472c10da6` |
| fund pool | `0x4f96991c44adc0e35dce096e866663dfeb4779ab15319b70a3ff25862e6eaaeb` |
| **A1 sponsored ✓** | `0x0a47b707c00a6f586c5a39a214e016fa8c0a2f1c117ad763ac844475d8dbd1bf` |
| **A2 sponsored ✓** | `0x44e6d5491be159b154f3293653252ea9d3349a9324c021d2b99b45a451fa0346` |
| **A3 sponsored ✓** | `0x122fa7c5a2a49e5b006d82c23bc21acb84f0c890298eff523b246fe9eb4b1407` |
| **A4 QuotaExceeded ✗** | `0xa4474a3ebfa4ac8acbe9747c4aefa7b5e69c23c261f2a7ea88dbedb851839bbe` |
| **B PerCallCapExceeded ✗** | `0x45e31992f7407eebfc53ce3a802e377e09204ab584d37421523dd006670e1e31` |
| **B TargetNotAllowed ✗** | `0x5fc4e796a7652fb5d9e625ae47751d4542577ef5da22a30a4cb93bc1fa2c92a8` |

Post-test state verified on-chain: `remainingQuota(user) = 0`,
`poolWei() = 0` (all 0.00003 PHRS reimbursed to the relayer across A1–A3),
`check()` returns `quota exceeded for window` / `per-call cap exceeded` /
`target/selector not allowlisted` for the three boundary cases.

## Run it yourself
```bash
# tests (9/9, incl. fuzz: quota can never be exceeded)
forge test -vv

# deploy (needs a testnet wallet funded with PHRS)
PRIVATE_KEY=0x... forge script script/Deploy.s.sol --rpc-url atlantic --broadcast
```

## Layout
- `src/GasQuotaGuard.sol` — the policy/enforcement contract
- `src/DemoApp.sol` — demo sponsored action
- `test/GasQuotaGuard.t.sol` — boundary + fuzz tests
- `script/Deploy.s.sol` — Atlantic deploy + allowlist + pool funding

## Roadmap
ERC-4337 paymaster adapter (EntryPoint v0.7 is live on Atlantic), per-app
sub-policies, signed user intents (EIP-712) so relayers can't impersonate
users, and a sponsor dashboard reading `SponsoredCall` events.

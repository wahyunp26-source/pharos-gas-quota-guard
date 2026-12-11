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
- **Test A — quota:** quota = 3, send 5 sponsored calls for one user →
  3 succeed, calls 4 and 5 **revert `QuotaExceeded`** (tx hashes below).
- **Test B — caps/allowlist:** a call above `perCallCapWei` reverts
  `PerCallCapExceeded`; a non-allowlisted selector reverts
  `TargetNotAllowed` (tx hashes below).

### Live deployment (Atlantic Testnet)
> Filled after deploy — contract addresses + boundary tx hashes go here.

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

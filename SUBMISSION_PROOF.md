# On-Chain Proof — GasQuotaGuard (Pharos Atlantic, chain 688689)

- GasQuotaGuard: 0xb525396dfa97d5b367b2aa7b2d06986bc7c03db4
- DemoApp: 0xc68bf7b3c875893e7c2fb66d585adff2f6e7b8ad
- Account B (deployer/relayer): 0x03250de8866FA06F3059071Ca365843D26935295
- Explorer: https://atlantic.pharosscan.xyz
- Demo video: https://youtu.be/h46lXL3CTx0

Policy: quota 3/day, per-call cap 0.00001 PHRS, total budget 0.0001 PHRS, pool funded 0.00003 PHRS.

## Boundary A — quota
- A1 sponsored OK: 0x0a47b707c00a6f586c5a39a214e016fa8c0a2f1c117ad763ac844475d8dbd1bf
- A2 sponsored OK: 0x44e6d5491be159b154f3293653252ea9d3349a9324c021d2b99b45a451fa0346
- A3 sponsored OK: 0x122fa7c5a2a49e5b006d82c23bc21acb84f0c890298eff523b246fe9eb4b1407
- A4 reverts QuotaExceeded: 0xa4474a3ebfa4ac8acbe9747c4aefa7b5e69c23c261f2a7ea88dbedb851839bbe

## Boundary B — cap + allowlist
- PerCallCapExceeded: 0x45e31992f7407eebfc53ce3a802e377e09204ab584d37421523dd006670e1e31
- TargetNotAllowed: 0x5fc4e796a7652fb5d9e625ae47751d4542577ef5da22a30a4cb93bc1fa2c92a8

Post-test: remainingQuota(user)=0, poolWei()=0 (pool fully reimbursed to relayer).

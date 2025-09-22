# Microcrop Liquidity & Tokenomics

Status: Phase 1 (closed, non-transferable LP positions)
Scope: Smart contract layer (on-chain economics), excluding off-chain fiat ↔ USDC handling via Pretium.

## 1. Capital Structure
- Underlying asset: USDC (6 decimals) on Base (Chain ID 8453).
- Liquidity providers deposit USDC into `LiquidityProvider.sol`.
- They receive a non-transferable accounting token (`MicrocropLPToken`, symbol `mcLP`).
- Token mint/burn reflects proportional share; external transfers are disabled (enforced in `_update`).

## 2. Why Non-Transferable Now?
| Reason | Benefit |
|--------|---------|
| Prevent secondary speculation | Focus on underwriting integrity versus token market dynamics |
| Simplify AML/KYC compliance | LP identities remain stable (mapping / role-based) |
| Avoid drift between ERC20 balance and internal accounting | Locked to original provider => deterministic yield math |
| Faster audits & reduced surface | No transfer edge cases (re-entrancy, flash-in/out) |

Future upgrade path: Replace with ERC4626 or make token transferable once capital decentralization / composability is a near-term requirement.

## 3. Share & Valuation Mechanics
Let:
- `totalLiquidity` = sum of live USDC held by contract
- `totalLPTokens` = total outstanding shares (scaled 1:1 at first deposit)

Mint (deposit `A` USDC):
```
if totalLPTokens == 0 => minted = A
else minted = A * totalLPTokens / totalLiquidity_before
```

Burn (withdraw `S` shares):
```
redeemUSDC = S * totalLiquidity / totalLPTokens
```

Invariant: Proportional ownership preserved across any sequence of deposits/withdrawals.

## 4. Yield Model
- Base APY: `baseYieldRate` (basis points / year). Example: 1200 = 12%.
- Performance Bonus: `performanceBonus` (bps) applied additively (e.g. good loss ratio season).
- Linear accrual (no compounding) between `lastRewardClaim` timestamps:
```
yield = principal * (baseYieldRate + performanceBonus) * dt / (BASIS_POINTS * SECONDS_PER_YEAR)
```
- Rewards are paid from the same USDC pool balance (must ensure solvency versus claims + reserve).

## 5. Lock & Exit Constraints
- Each deposit resets `seasonLockEnd = block.timestamp + 180 days` (config constant `SEASON_LOCK_PERIOD`).
- Multiple deposits extend lock (current simple model); future refinement may track tranches.
- Withdrawal blocked until lock expired. Partial withdrawals burn proportional principal.

## 6. Reserve & Claims Interaction
The LP pool indirectly backs the insurance reserve:
- `InsurancePool` enforces 20% reserve ratio on total active coverage.
- Claims move USDC from `InsurancePool` to `LiquidityProvider` (`requestPayout` path) then onward off-chain (Pretium payout bridging). (Present model: InsurancePool transfers directly to LP contract for escrow transparency.)
- Yield distribution must not erode ability to satisfy future claims; governance expected to tune `baseYieldRate` accordingly.

## 7. Risk Controls (Phase 1)
| Vector | Mitigation |
|--------|------------|
| Pool depletion by oversized claim | Per-policy (10%) & per-location (30%) caps in `InsurancePool` |
| Temporal clustering | Monthly payout throttle (50% of pool) |
| Reserve erosion | 20% mandatory reserve ratio guardrail |
| Moral hazard / speculative LP churn | 180-day lock + non-transferable shares |

## 8. Future Extensions (Planned Sequencing)
1. Implement oracle → pool policy introspection (for automated trigger batching).
2. Introduce dynamic performance bonus scaling (loss ratio bands).
3. Upgrade share model to ERC4626 (optional) for DeFi composability.
4. Slippage / freshness safeguards on weather ingestion.
5. Tranche-based locking (independent vesting per deposit).

## 9. Migration Strategy to Transferable Shares
Steps when enabling transferability:
1. Remove `_update` restriction in `MicrocropLPToken`.
2. Eliminate `lpTokensOwned` duplication in provider struct (derive from ERC20 balance).
3. Freeze snapshot before change; publish migration notice.
4. Audit new invariants (flash deposit/withdraw influence on reward accrual & claim timing).
5. Optionally wrap into ERC4626 interface for standardized tooling.

## 10. Economic Monitoring KPIs
- Active coverage / total liquidity ratio.
- Reserve headroom: `(availableLiquidity - requiredReserve) / requiredReserve`.
- Loss ratio: `claimsPaid / premiumsCollected` (seasonal & rolling).
- Yield sustainability: `rewardsDistributed / (premiums + organic yield sources)`.
- Geographic concentration: top location coverage %.

## 11. Rationale Summary
The Phase 1 tokenomics prioritize underwriting safety, deterministic accounting, and low audit complexity over market liquidity or composability. Non-transferability removes an entire category of behavioral + technical risk while the product-market fit of decentralized capital is validated.

---
© 2025 Microcrop – This document reflects current deployed logic; update alongside any contract changes.

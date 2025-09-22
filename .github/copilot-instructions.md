# Microcrop EVM – AI Coding Agent Instructions

Focus: Production-grade parametric crop insurance smart contracts for Kenyan smallholder farmers on Base (Chain ID 8453). Priorities: correctness, weather trigger integrity (time-based logic), economic/risk constraints, role security, gas-aware patterns, deterministic testability.

## 1. Core Architecture (Key Contracts)
- `InsurancePool.sol`: Policy lifecycle, claim execution, pool risk controls. Tracks coverage, reserves (20%), per-location and per-policy caps, monthly payout throttling. Claims initiated ONLY by holder of `WEATHER_ORACLE_ROLE` (the on-chain oracle agent). Premium USDC pulled from caller of `createPolicy` (a backend role address) using `safeTransferFrom`.
- `WeatherOracle.sol`: Ingests periodic weather readings (scaled: temp & rainfall *100). Derives triggers using: rolling 7‑day rainfall windows (<10mm drought), 3+ consecutive heat days (>35°C), single-day flood (>100mm). NOTE: `_getPolicyDates` + `_getPolicyInfo` are currently stubs returning zeros/false – any new trigger logic relying on them must first implement interface calls to `InsurancePool`.
- `LiquidityProvider.sol`: Dual purpose vault + yield accrual. LP tokens proportional shares (no rebasing). Seasonal lock (180 days) enforced per provider. Yield = linear pro‑rata using `baseYieldRate + performanceBonus` (basis points, per year). Rewards are pulled (not auto-compounded) via `claimRewards`.
- `PolicyNFT.sol`: On-chain transparent policy record (metadata includes farmerId, phone, coverage, season, premium, status). Token URI is on-chain JSON (Base64) built from stored struct. Status mutability gated by `UPDATER_ROLE`.

## 2. Cross-Contract Flows
1. Deploy (see `script/Deploy.s.sol`): Oracle → LP → NFT → Pool, then wire oracle->pool and assign roles.
2. Policy creation: Backend (with `CLAIM_PROCESSOR_ROLE`) calls `createPolicy`, paying premium in USDC; pool updates coverage and emits `PolicyCreated` & `PremiumPaymentRequired` for off-chain DB sync & payment confirmation.
3. Weather ingestion: Backend weather service (with `WEATHER_PROVIDER_ROLE`) calls `submitWeatherData` hourly/daily; oracle accumulates per-day rainfall.
4. Trigger processing: Oracle role holder calls `processClaim` on pool after internally deciding (currently manual unless `processTriggeredClaims` is improved to fetch real policy data).
5. Payout: Pool transfers USDC to `LiquidityProvider` (acts as payout escrow) and emits `PayoutProcessed` + `PayoutInitiated` for bridging to M-Pesa via Pretium.

## 3. Critical Invariants / Guardrails
- Reserve: At least 20% of total active coverage retained (`RESERVE_RATIO`). Any code withdrawing or reallocating funds must not bypass `_getAvailableFunds` calculation.
- Geographic & concentration limits: Single policy ≤10% of pool balance; location aggregate ≤30% (prevents regional clustering risk). Respect `_validatePolicyLimits` when altering creation logic.
- Monthly payout throttle: `monthlyPayouts` capped at 50% of pool balance per 30-day epoch. Preserve in claim logic.
- Time semantics: All weather / rolling windows operate on integer day partitions `timestamp / 1 days`. Avoid off-by-one errors when extending logic.
- Scaling: Environmental metrics scaled by 100 (e.g., 35°C == 3500). Do not mix raw & scaled units.

## 4. Known Gaps / TODO Targets (Keep contained & explicit)
- `WeatherOracle._getPolicyDates` / `_getPolicyInfo`: Not implemented. Before automating `processTriggeredClaims`, extend `IInsurancePool` interface to expose policy data. Document & test.
- Oracle triggers ignore partial policy windows near start/end boundaries – if refining, unit test edge spans.
- No slippage/oracle freshness validation; if adding, emit explicit events for backend reconciliation.

## 5. Pattern & Style Conventions
- Roles: Always define new role constants as `bytes32 public constant NAME = keccak256("NAME")` at top of contract.
- Percentages: Basis points (denominator 10,000) except some caps using simple percent (e.g., 20, 30, 50) – do not confuse. Variable names like `payoutPercentage` imply basis points.
- Events: Emitted immediately after state mutation; adding new stateful logic must include an event for off-chain sync.
- Storage structs packed intentionally; avoid reordering fields that would increase slot usage without reason.
- External financial transfers always via `SafeERC20` and pulled (approve + transferFrom) OR pushed only after state updates (checks-effects-interactions observed).

## 6. Testing Guidance (Forge)
- Core commands: `forge test -vvv`, single file: `forge test --match-path test/InsurancePool.t.sol`.
- Mock token pattern: See `MockUSDC` inside `InsurancePool.t.sol` (6 decimals override). Reuse for new token-dependent tests.
- Determinism: Use `vm.warp` for temporal edge cases (rolling windows, lock expiry) and craft rainfall vectors via direct storage (or extend helpers) when adding conditions.

## 7. Scripts & Operational Workflow
- Deployment: `forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify` (writes `deployed-addresses.env`).
- Post-deploy role assignment: `script/SetupRoles.s.sol` uses env addresses & backend service wallets.
- Liquidity seeding: `script/AddLiquidity.s.sol` expects `LIQUIDITY_AMOUNT` (6 decimals) + allowance.

## 8. Safe Extension Examples
- Adding new trigger type (e.g., humidity stress): Implement private checker mirroring existing pattern, return tuple in `checkTriggerConditions` before fallback `(false, "", 0)`, assign distinct payout bps, add constant threshold and event if necessary.
- Exposing policy data to oracle: Add view function in `InsurancePool` returning `(bool isActive, string memory location, uint256 start, uint256 end)`; update interface & oracle stubs; add unit tests verifying correct trigger detection after implementation.

## 9. Avoid
- Writing upgradeability proxies (current contracts are simple deploy-once; adding proxies requires wide refactor & storage layout guarantees).
- Introducing floating point style scaling inconsistencies (stick to integer math + explicit scaling constants).
- Calling unimplemented oracle stubs for production automation—implement & test first.

## 10. Quick Reference Constants
- Reserve Ratio: 20%
- Max Single Policy: 10% pool balance
- Max Location Coverage: 30% pool balance
- Monthly Payout Cap: 50% pool balance
- Drought Threshold: <10mm / 7 days (1000 scaled)
- Heat Threshold: >35°C for 3 consecutive days (3500 scaled)
- Flood Threshold: ≥100mm in 1 day (10000 scaled)

Provide changes incrementally, maintain invariants, add events for any new externally-relevant state changes, and extend tests alongside logic modifications.

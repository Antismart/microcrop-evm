# Microcrop EVM Smart Contracts

Parametric crop insurance smart contracts for Kenyan smallholder farmers on Base (Ethereum L2). Provides automated, weather-triggered insurance integrated with M-Pesa payments through Pretium.

## System Overview

Microcrop is a Web3 crop insurance platform that:
- Operates through USSD (feature phones)
- Accepts M-Pesa payments via Pretium
- Uses real weather station data for automatic payouts
- Implements time-based weather monitoring (not instant readings)
- Uses rolling windows and consecutive readings for trigger conditions

## Smart Contracts

### Core Contracts

1. **InsurancePool.sol** - Core insurance logic
   - Policy creation and management
   - Claim processing with weather oracle integration
   - Risk management and pool limits
   - Premium collection and payout distribution

2. **WeatherOracle.sol** - Time-based weather trigger system
   - Continuous weather data monitoring
   - Rolling window drought detection
   - Consecutive temperature readings
   - Automated trigger condition evaluation

3. **LiquidityProvider.sol** - Pool capitalization
   - LP token system for pool funding
   - Yield calculation and rewards distribution
   - Seasonal lock periods aligned with crop cycles
   - Risk-adjusted returns based on weather volatility

4. **PolicyNFT.sol** - Transparent policy records
   - NFT-based policy representation
   - On-chain metadata with policy details
   - Status tracking (active, claimed, expired)
   - Farmer portfolio management

## Architecture

```
┌─────────────────┐    ┌─────────────────┐    ┌─────────────────┐
│   Weather API   │───▶│ WeatherOracle   │───▶│ InsurancePool   │
└─────────────────┘    └─────────────────┘    └─────────────────┘
                                                        │
┌─────────────────┐    ┌─────────────────┐             │
│  Pretium API    │───▶│  Backend API    │◀────────────┘
└─────────────────┘    └─────────────────┘             │
                                                        ▼
┌─────────────────┐    ┌─────────────────┐    ┌─────────────────┐
│   M-Pesa API    │───▶│   PolicyNFT     │◀───│LiquidityProvider│
└─────────────────┘    └─────────────────┘    └─────────────────┘
```

## Deployment

### Prerequisites

1. Install Foundry:
```bash
curl -L https://foundry.paradigm.xyz | bash
foundryup
```

2. Clone and setup:
```bash
git clone <repository>
cd microcrop-evm
forge install
cp .env.example .env
```

3. Configure environment variables in `.env`

### Deploy to Base Mainnet

```bash
# Deploy all contracts
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify

# Setup roles for backend services
forge script script/SetupRoles.s.sol --rpc-url $RPC_URL --broadcast

# Add initial liquidity
forge script script/AddLiquidity.s.sol --rpc-url $RPC_URL --broadcast
```

## Weather Trigger Logic

### Drought Detection (Most Common)
- Monitors rolling 7-day rainfall windows during policy period
- Triggers if ANY 7-day period has < 10mm total rainfall
- Uses accumulated daily rainfall data

### Extreme Heat
- Requires 3+ consecutive days above 35°C
- Checks temperature readings with daily timestamps
- Validates consecutive day requirement

### Flood Protection
- Triggers on > 100mm rainfall in any 24-hour period
- Uses daily rainfall accumulation
- Immediate trigger once threshold exceeded

## Integration Points

### Backend Event Monitoring
```solidity
event PolicyCreated(uint256 indexed policyId, string farmerId, string location);
event ClaimTriggered(uint256 indexed policyId, string condition, uint256 payoutAmount);
event WeatherDataReceived(string indexed location, uint256 timestamp);
event PayoutProcessed(uint256 indexed policyId, string farmerPhone, uint256 amount);
```

### Pretium Payment Flow
```
Farmer M-Pesa → Pretium API → USDC (Base) → Smart Contract → Policy Created
Smart Contract Claim → USDC → Pretium API → M-Pesa → Farmer Account
```

## Configuration

### Base Mainnet Addresses
- **USDC**: `0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913`
- **Chain ID**: 8453
- **Block Time**: ~2 seconds

### Initial Parameters
- **Minimum Policy**: 5,000 KES worth of USDC
- **Maximum Policy**: 500,000 KES worth of USDC
- **Drought Threshold**: 10mm per 7 days
- **Heat Threshold**: 35°C for 3 consecutive days
- **Pool Reserve Ratio**: 20%

## Security Features

### Role-Based Access Control
- `WEATHER_ORACLE_ROLE`: Weather data submission
- `ADMIN_ROLE`: Emergency functions, parameter updates
- `CLAIM_PROCESSOR_ROLE`: Automated claim processing
- `POOL_MANAGER_ROLE`: Reserve management, LP operations

### Economic Security
- Maximum 80% pool utilization (20% reserve)
- Per-farmer limits (max 10% of pool per individual)
- Geographic risk distribution (max 30% in single location)
- Temporal claim limits (max 50% payouts per month)

### Gas Optimization
- Packed structs to minimize storage slots
- Event-based historical data storage
- Batch operations for multiple policies
- Optimized weather data indexing

## Testing

Run the comprehensive test suite:

```bash
# Run all tests
forge test

# Run specific test files
forge test --match-path test/InsurancePool.t.sol
forge test --match-path test/WeatherOracle.t.sol
forge test --match-path test/LiquidityProvider.t.sol
forge test --match-path test/PolicyNFT.t.sol

# Run with detailed output
forge test -vvv

# Generate coverage report
forge coverage
```

## Usage Examples

### Creating a Policy (Backend Integration)
```solidity
uint256 policyId = insurancePool.createPolicy(
    "farmer123",           // Database reference
    "+254712345678",       // M-Pesa number for payouts
    "nairobi",            // Weather monitoring location
    "maize",              // Crop type
    50000 * 1e6,          // 50k USDC coverage
    5000 * 1e6,           // 5k USDC premium
    block.timestamp,       // Season start
    block.timestamp + 120 days  // Season end
);
```

### Submitting Weather Data
```solidity
weatherOracle.submitWeatherData(
    "nairobi",
    2800,     // 28°C (scaled by 100)
    500,      // 5mm rainfall (scaled by 100)
    6500,     // 65% humidity (scaled by 100)
    1200,     // 12 km/h wind speed (scaled by 100)
    "weatherxm"
);
```

### Processing Claims
```solidity
bool success = insurancePool.processClaim(
    policyId,
    "drought",
    8000,     // 80% payout
    weatherDataHash
);
```

## Monitoring & Analytics

Track key metrics:
- Total active coverage
- Claims payout ratio
- Weather trigger frequency
- LP yield performance
- Geographic risk distribution

## Build & Deploy

### Build
```bash
forge build
```

### Test
```bash
forge test
```

### Format
```bash
forge fmt
```

### Deploy
```bash
forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify
```

## Support

Built for Kenyan farmers, powered by Base.
# microcrop-evm

You are an expert Solidity smart contract developer tasked with creating a parametric crop insurance system for Kenyan smallholder farmers on Base (Ethereum L2). Build production-ready smart contracts that integrate with existing backend infrastructure and Pretium payment rails.
System Overview
Microcrop is a Web3 crop insurance platform that provides automated, weather-triggered insurance to farmers in Kenya. The system operates through USSD (feature phones), accepts M-Pesa payments, and uses real weather station data to trigger automatic payouts.
Key Requirements
Weather Trigger Logic - CRITICAL
Weather monitoring is CONTINUOUS, not instant. The system:

Monitors weather patterns over TIME PERIODS (7 days, 14 days, etc.)
Uses ACCUMULATED data to determine trigger conditions
Implements ROLLING WINDOWS for drought detection
Requires CONSECUTIVE readings for temperature triggers
Uses THRESHOLD CROSSING with time-based validation

Example Trigger Conditions:

Drought: Total rainfall < 10mm over ANY 7-day period during policy term
Extreme Heat: Temperature > 35°C for 3+ CONSECUTIVE days
Flood: > 100mm rainfall in ANY 24-hour period
Crop Stress: Combination of low rainfall + high temperature over 14-day window

Integration Architecture
Payment Flow (Pretium Integration):
Farmer M-Pesa → Pretium API → USDC (Base) → Smart Contract → Policy Created
Smart Contract Claim → USDC → Pretium API → M-Pesa → Farmer Account
Backend Integration Points:

Weather data submitted hourly by authorized backend service
Database synchronization via events and transaction monitoring
USSD interface maintained for farmer interactions
PostgreSQL database with tables: farmers, policies, claims, weather_data

Smart Contract Specifications
Create 4 main contracts with the following detailed specifications:
1. InsurancePool.sol - Core Insurance Logic
Primary Functions:
solidity// Policy creation after Pretium payment confirmation
function createPolicy(
    string memory farmerId,           // Database reference
    string memory farmerPhone,        // For payout routing
    string memory location,           // Weather monitoring location
    string memory cropType,           // "maize", "rice", "wheat", "beans", "tomatoes"
    uint256 coverageAmount,           // In USDC (6 decimals)
    uint256 premium,                  // In USDC (6 decimals)
    uint256 seasonStartDate,          // Unix timestamp
    uint256 seasonEndDate             // Unix timestamp (typically 4-6 months)
) external returns (uint256 policyId);

// Claim processing triggered by weather oracle
function processClaim(
    uint256 policyId,
    string memory triggerCondition,   // "drought", "extreme_heat", etc.
    uint256 payoutPercentage,         // Basis points (8000 = 80%)
    bytes32 weatherDataHash           // Hash of weather readings that triggered claim
) external onlyWeatherOracle returns (bool);
Policy Structure:
soliditystruct Policy {
    uint256 id;
    string farmerId;              // Backend database reference
    string farmerPhone;           // For Pretium payout routing
    string location;              // "nairobi", "mombasa", etc.
    string cropType;
    uint256 coverageAmount;       // USDC amount (6 decimals)
    uint256 premium;              // USDC amount paid
    uint256 seasonStart;          // Policy period start
    uint256 seasonEnd;            // Policy period end
    bool isActive;
    bool claimProcessed;
    uint256 claimAmount;          // Payout amount if claimed
    string triggerCondition;      // What caused the claim
    uint256 createdAt;
}
Pool Management:

Minimum reserve requirements (20% of total coverage)
Maximum single policy limits (to prevent pool depletion)
Emergency pause mechanisms for extreme weather events
LP withdrawal limits during active claims

2. WeatherOracle.sol - Time-Based Trigger System
Weather Data Structure:
soliditystruct WeatherReading {
    string location;
    uint256 timestamp;
    int256 temperature;           // Celsius * 100 (2550 = 25.5°C)
    uint256 rainfall;            // Millimeters * 100 (230 = 2.3mm)
    uint256 humidity;            // Percentage * 100 (6550 = 65.5%)
    uint256 windSpeed;           // km/h * 100
    string source;               // "weatherxm"
    bytes32 dataHash;            // For integrity verification
}

struct TriggerCondition {
    string conditionType;         // "drought", "extreme_heat", "flood"
    uint256 threshold;           // Condition-specific threshold
    uint256 duration;            // Time window in seconds
    bool requiresConsecutive;    // For temperature triggers
    uint256 payoutPercentage;    // Basis points for this trigger
}
Core Trigger Functions:
solidity// Submit weather data (called hourly by backend)
function submitWeatherData(
    string memory location,
    int256 temperature,
    uint256 rainfall,
    uint256 humidity,
    uint256 windSpeed,
    string memory source
) external onlyAuthorized;

// Check all trigger conditions for a location
function checkTriggerConditions(
    string memory location,
    uint256 policyId
) external view returns (
    bool triggered,
    string memory conditionType,
    uint256 payoutPercentage
);

// Get rainfall sum over specified days
function getRainfallSum(
    string memory location,
    uint256 days
) external view returns (uint256 totalRainfall);

// Check consecutive days above/below threshold
function checkConsecutiveDays(
    string memory location,
    int256 threshold,
    bool above,
    uint256 requiredDays
) external view returns (bool met);
Trigger Condition Implementation:

Drought Detection: Rolling 7-day rainfall windows, check if ANY 7-day period < 10mm
Heat Stress: Check for 3+ consecutive days > 35°C during policy period
Flood Protection: Any 24-hour period > 100mm rainfall
Seasonal Patterns: Different thresholds for different crop growth stages

3. LiquidityProvider.sol - Pool Capitalization
LP Token System:
solidity// ERC20 LP token representing pool shares
contract MicrocropLPToken is ERC20 {
    function mint(address to, uint256 amount) external onlyPool;
    function burn(address from, uint256 amount) external onlyPool;
}

// LP management functions
function addLiquidity(uint256 usdcAmount) external returns (uint256 lpTokens);
function removeLiquidity(uint256 lpTokens) external returns (uint256 usdcAmount);
function calculateYield(address lpProvider) external view returns (uint256 yield);
function claimRewards() external returns (uint256 rewards);
Yield Calculation Logic:

Base yield from premium collection
Performance bonuses for low-claim seasons
Seasonal lock periods (4-6 months aligned with crop cycles)
Risk-adjusted returns based on weather volatility

4. PolicyNFT.sol - Transparency & Records
NFT Metadata:
soliditystruct PolicyMetadata {
    string farmerId;
    string location;
    string cropType;
    uint256 coverageAmount;
    uint256 seasonStart;
    uint256 seasonEnd;
    string status;              // "active", "claimed", "expired"
    string imageURI;            // Visual representation
}
Critical Implementation Details
Weather Monitoring Algorithm
Drought Detection (Most Common Trigger):
solidityfunction checkDroughtCondition(string memory location, uint256 policyStart, uint256 policyEnd) 
    internal view returns (bool) {
    
    uint256 currentTime = policyStart;
    
    // Check every possible 7-day window during policy period
    while (currentTime + 7 days <= policyEnd) {
        uint256 weeklyRainfall = getRainfallSum(location, currentTime, currentTime + 7 days);
        
        if (weeklyRainfall < 1000) { // 10.00mm = 1000 (scaled by 100)
            return true; // Drought condition met
        }
        
        currentTime += 1 days; // Slide the window by 1 day
    }
    
    return false;
}
Security & Access Control
Role-Based Security:

WEATHER_ORACLE_ROLE: Backend service for weather data submission
ADMIN_ROLE: Emergency functions, parameter updates
CLAIM_PROCESSOR_ROLE: Automated claim processing
POOL_MANAGER_ROLE: Reserve management, LP operations

Economic Security:

Maximum 80% pool utilization (20% always in reserve)
Per-farmer limits (max 10% of pool per individual)
Geographic risk distribution (max 30% in single location)
Temporal claim limits (max 50% payouts per month)

Gas Optimization
Efficient Data Storage:

Pack structs to minimize storage slots
Use events for historical data (cheaper than storage)
Batch operations for multiple policies
View functions for complex calculations

Optimized Weather Queries:

Index weather data by location and date
Cache recent calculations
Use mapping structures for O(1) lookups

Integration Requirements
Backend Event Handling
solidity// Events for backend synchronization
event PolicyCreated(uint256 indexed policyId, string farmerId, string location);
event ClaimTriggered(uint256 indexed policyId, string condition, uint256 payoutAmount);
event WeatherDataReceived(string indexed location, uint256 timestamp);
event PayoutProcessed(uint256 indexed policyId, string farmerPhone, uint256 amount);
Pretium Integration Points
solidity// Custom events for payment processing
event PremiumPaymentRequired(uint256 indexed policyId, string farmerPhone, uint256 amount);
event PayoutInitiated(uint256 indexed policyId, string farmerPhone, uint256 amount);
Testing Requirements
Unit Tests:

Weather trigger logic with various scenarios
Policy lifecycle (creation, monitoring, payout, expiry)
LP deposit/withdrawal under different market conditions
Access control and security mechanisms

Integration Tests:

Multi-policy scenarios with shared weather data
Pool depletion and recovery scenarios
Seasonal transitions and policy renewals
Emergency pause and resume procedures

Scenario Tests:

Major drought affecting 70% of policies
Flash floods in specific regions
LP liquidity crunch during high-claim seasons
False weather data attack scenarios

Deployment Configuration
Base Mainnet Addresses:

USDC: 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913
Chain ID: 8453
Block time: ~2 seconds
Gas limit considerations for batch operations

Initial Parameters:

Minimum policy: 5,000 KES worth of USDC
Maximum policy: 500,000 KES worth of USDC
Drought threshold: 10mm per 7 days
Heat threshold: 35°C for 3 consecutive days
Pool reserve ratio: 20%

Success Criteria
The contracts are production-ready when:

✅ Weather monitoring works over TIME PERIODS, not instant readings
✅ Trigger conditions use ROLLING WINDOWS and CONSECUTIVE readings
✅ Integration with Pretium payment rails is seamless
✅ LP system provides sustainable yield for pool capitalization
✅ Gas costs are optimized for high transaction volume
✅ Security measures prevent manipulation and ensure fund safety
✅ Backend integration points work with existing PostgreSQL database
✅ All edge cases are handled (pool depletion, extreme weather, etc.)

Build professional, production-grade smart contracts that will handle real money and serve actual farmers. Focus on robust weather monitoring logic, economic security, and seamless integration with the existing system architecture.
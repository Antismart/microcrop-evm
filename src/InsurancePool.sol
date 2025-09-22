// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./interfaces/IWeatherOracle.sol";
import "./interfaces/ILiquidityProvider.sol";

contract InsurancePool is AccessControl, ReentrancyGuard, Pausable {
    using SafeERC20 for IERC20;

    bytes32 public constant WEATHER_ORACLE_ROLE = keccak256("WEATHER_ORACLE_ROLE");
    bytes32 public constant CLAIM_PROCESSOR_ROLE = keccak256("CLAIM_PROCESSOR_ROLE");
    bytes32 public constant POOL_MANAGER_ROLE = keccak256("POOL_MANAGER_ROLE");

    struct Policy {
        uint256 id;
        string farmerId;
        string farmerPhone;
        string location;
        string cropType;
        uint256 coverageAmount;
        uint256 premium;
        uint256 seasonStart;
        uint256 seasonEnd;
        bool isActive;
        bool claimProcessed;
        uint256 claimAmount;
        string triggerCondition;
        uint256 createdAt;
    }

    IERC20 public immutable USDC;
    IWeatherOracle public weatherOracle;
    ILiquidityProvider public liquidityProvider;

    uint256 public nextPolicyId = 1;
    mapping(uint256 => Policy) public policies;
    mapping(string => uint256[]) public farmerPolicies;
    mapping(string => uint256[]) public locationPolicies;

    uint256 public constant RESERVE_RATIO = 20; // 20% reserve requirement
    uint256 public constant MAX_SINGLE_POLICY_PERCENTAGE = 10; // 10% of pool max
    uint256 public constant MAX_LOCATION_PERCENTAGE = 30; // 30% per location max
    uint256 public constant MAX_MONTHLY_PAYOUT_PERCENTAGE = 50; // 50% per month max
    uint256 public constant BASIS_POINTS = 10000;

    uint256 public totalActiveCoverage;
    uint256 public totalPremiumsCollected;
    uint256 public totalClaimsPaid;
    mapping(string => uint256) public locationCoverage;
    mapping(uint256 => uint256) public monthlyPayouts; // month timestamp => total payouts

    event PolicyCreated(
        uint256 indexed policyId,
        string farmerId,
        string location,
        uint256 coverageAmount,
        uint256 premium
    );

    event ClaimTriggered(
        uint256 indexed policyId,
        string condition,
        uint256 payoutAmount,
        bytes32 weatherDataHash
    );

    event PayoutProcessed(
        uint256 indexed policyId,
        string farmerPhone,
        uint256 amount
    );

    event PremiumPaymentRequired(
        uint256 indexed policyId,
        string farmerPhone,
        uint256 amount
    );

    event PayoutInitiated(
        uint256 indexed policyId,
        string farmerPhone,
        uint256 amount
    );

    constructor(
        address _usdc,
        address _weatherOracle,
        address _liquidityProvider
    ) {
        USDC = IERC20(_usdc);
        weatherOracle = IWeatherOracle(_weatherOracle);
        liquidityProvider = ILiquidityProvider(_liquidityProvider);

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(POOL_MANAGER_ROLE, msg.sender);
    }

    function createPolicy(
        string memory farmerId,
        string memory farmerPhone,
        string memory location,
        string memory cropType,
        uint256 coverageAmount,
        uint256 premium,
        uint256 seasonStartDate,
        uint256 seasonEndDate
    ) external onlyRole(CLAIM_PROCESSOR_ROLE) nonReentrant whenNotPaused returns (uint256 policyId) {
        require(bytes(farmerId).length > 0, "Invalid farmer ID");
        require(bytes(farmerPhone).length > 0, "Invalid farmer phone");
        require(bytes(location).length > 0, "Invalid location");
        require(bytes(cropType).length > 0, "Invalid crop type");
        require(coverageAmount > 0, "Invalid coverage amount");
        require(premium > 0, "Invalid premium amount");
        require(seasonStartDate < seasonEndDate, "Invalid season dates");
        require(seasonStartDate >= block.timestamp, "Season must start in future");

        _validatePolicyLimits(location, coverageAmount);

        policyId = nextPolicyId++;

        Policy storage policy = policies[policyId];
        policy.id = policyId;
        policy.farmerId = farmerId;
        policy.farmerPhone = farmerPhone;
        policy.location = location;
        policy.cropType = cropType;
        policy.coverageAmount = coverageAmount;
        policy.premium = premium;
        policy.seasonStart = seasonStartDate;
        policy.seasonEnd = seasonEndDate;
        policy.isActive = true;
        policy.claimProcessed = false;
        policy.createdAt = block.timestamp;

        farmerPolicies[farmerId].push(policyId);
        locationPolicies[location].push(policyId);

        totalActiveCoverage += coverageAmount;
        totalPremiumsCollected += premium;
        locationCoverage[location] += coverageAmount;

        USDC.safeTransferFrom(msg.sender, address(this), premium);

        emit PolicyCreated(policyId, farmerId, location, coverageAmount, premium);
        emit PremiumPaymentRequired(policyId, farmerPhone, premium);

        return policyId;
    }

    function processClaim(
        uint256 policyId,
        string memory triggerCondition,
        uint256 payoutPercentage,
        bytes32 weatherDataHash
    ) external onlyRole(WEATHER_ORACLE_ROLE) nonReentrant returns (bool) {
        require(policies[policyId].id != 0, "Policy does not exist");
        require(policies[policyId].isActive, "Policy not active");
        require(!policies[policyId].claimProcessed, "Claim already processed");
        require(payoutPercentage <= BASIS_POINTS, "Invalid payout percentage");

        Policy storage policy = policies[policyId];
        require(block.timestamp >= policy.seasonStart, "Season not started");
        require(block.timestamp <= policy.seasonEnd, "Season ended");

        uint256 payoutAmount = (policy.coverageAmount * payoutPercentage) / BASIS_POINTS;

        _validateMonthlyPayoutLimits(payoutAmount);
        require(_getAvailableFunds() >= payoutAmount, "Insufficient pool funds");

        policy.claimProcessed = true;
        policy.claimAmount = payoutAmount;
        policy.triggerCondition = triggerCondition;
        policy.isActive = false;

        totalActiveCoverage -= policy.coverageAmount;
        totalClaimsPaid += payoutAmount;
        locationCoverage[policy.location] -= policy.coverageAmount;

        uint256 currentMonth = _getCurrentMonth();
        monthlyPayouts[currentMonth] += payoutAmount;

        if (payoutAmount > 0) {
            USDC.safeTransfer(address(liquidityProvider), payoutAmount);
        }

        emit ClaimTriggered(policyId, triggerCondition, payoutAmount, weatherDataHash);
        emit PayoutProcessed(policyId, policy.farmerPhone, payoutAmount);
        emit PayoutInitiated(policyId, policy.farmerPhone, payoutAmount);

        return true;
    }

    function expirePolicy(uint256 policyId) external onlyRole(POOL_MANAGER_ROLE) {
        require(policies[policyId].id != 0, "Policy does not exist");
        require(policies[policyId].isActive, "Policy not active");
        require(block.timestamp > policies[policyId].seasonEnd, "Season not ended");

        Policy storage policy = policies[policyId];
        policy.isActive = false;

        totalActiveCoverage -= policy.coverageAmount;
        locationCoverage[policy.location] -= policy.coverageAmount;
    }

    function _validatePolicyLimits(string memory location, uint256 coverageAmount) internal view {
        uint256 poolBalance = _getPoolBalance();

        require(
            coverageAmount <= (poolBalance * MAX_SINGLE_POLICY_PERCENTAGE) / 100,
            "Coverage exceeds single policy limit"
        );

        require(
            locationCoverage[location] + coverageAmount <= (poolBalance * MAX_LOCATION_PERCENTAGE) / 100,
            "Location coverage limit exceeded"
        );

        uint256 requiredReserve = (totalActiveCoverage + coverageAmount) * RESERVE_RATIO / 100;
        require(
            poolBalance >= requiredReserve,
            "Insufficient reserve ratio"
        );
    }

    function _validateMonthlyPayoutLimits(uint256 payoutAmount) internal view {
        uint256 currentMonth = _getCurrentMonth();
        uint256 monthlyTotal = monthlyPayouts[currentMonth] + payoutAmount;
        uint256 monthlyLimit = (_getPoolBalance() * MAX_MONTHLY_PAYOUT_PERCENTAGE) / 100;

        require(monthlyTotal <= monthlyLimit, "Monthly payout limit exceeded");
    }

    function _getPoolBalance() internal view returns (uint256) {
        return USDC.balanceOf(address(this)) + liquidityProvider.getTotalLiquidity();
    }

    function _getAvailableFunds() internal view returns (uint256) {
        uint256 totalBalance = _getPoolBalance();
        uint256 requiredReserve = totalActiveCoverage * RESERVE_RATIO / 100;

        return totalBalance > requiredReserve ? totalBalance - requiredReserve : 0;
    }

    function _getCurrentMonth() internal view returns (uint256) {
        return (block.timestamp / 30 days) * 30 days;
    }

    function getPolicy(uint256 policyId) external view returns (Policy memory) {
        return policies[policyId];
    }

    function getFarmerPolicies(string memory farmerId) external view returns (uint256[] memory) {
        return farmerPolicies[farmerId];
    }

    function getLocationPolicies(string memory location) external view returns (uint256[] memory) {
        return locationPolicies[location];
    }

    function getPoolStats() external view returns (
        uint256 totalBalance,
        uint256 activeCoverage,
        uint256 premiumsCollected,
        uint256 claimsPaid,
        uint256 availableFunds
    ) {
        return (
            _getPoolBalance(),
            totalActiveCoverage,
            totalPremiumsCollected,
            totalClaimsPaid,
            _getAvailableFunds()
        );
    }

    function setWeatherOracle(address _weatherOracle) external onlyRole(DEFAULT_ADMIN_ROLE) {
        weatherOracle = IWeatherOracle(_weatherOracle);
    }

    function setLiquidityProvider(address _liquidityProvider) external onlyRole(DEFAULT_ADMIN_ROLE) {
        liquidityProvider = ILiquidityProvider(_liquidityProvider);
    }

    function pause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }

    function emergencyWithdraw(uint256 amount) external onlyRole(DEFAULT_ADMIN_ROLE) whenPaused {
        require(amount <= USDC.balanceOf(address(this)), "Insufficient balance");
        USDC.safeTransfer(msg.sender, amount);
    }
}
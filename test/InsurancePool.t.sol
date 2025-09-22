// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/InsurancePool.sol";
import "../src/WeatherOracle.sol";
import "../src/LiquidityProvider.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// Lightweight mock USDC with 6 decimals
contract MockUSDC is ERC20 {
    constructor() ERC20("USD Coin", "USDC") {
        _mint(msg.sender, 1_000_000 * 1e6);
    }
    function mint(address to, uint256 amount) external { _mint(to, amount); }
    function decimals() public pure override returns (uint8) { return 6; }
}

contract InsurancePoolTest is Test {
    InsurancePool public insurancePool;
    WeatherOracle public weatherOracle;
    LiquidityProvider public liquidityProvider;
    MockUSDC public usdc;

    address public admin = address(0x1);
    address public weatherProvider = address(0x2);
    address public claimProcessor = address(0x3);
    address public farmer = address(0x4);

    uint256 constant COVERAGE_AMOUNT = 50_000 * 1e6; // 50k USDC
    uint256 constant PREMIUM_AMOUNT = 5_000 * 1e6;   // 5k USDC

    function setUp() public {
        vm.startPrank(admin);
        usdc = new MockUSDC();
        weatherOracle = new WeatherOracle(address(0));
        liquidityProvider = new LiquidityProvider(address(usdc), 1200, block.timestamp + 180 days);
        insurancePool = new InsurancePool(address(usdc), address(weatherOracle), address(liquidityProvider));

        weatherOracle.setInsurancePool(address(insurancePool));

        // Roles
        insurancePool.grantRole(insurancePool.WEATHER_ORACLE_ROLE(), address(weatherOracle));
        insurancePool.grantRole(insurancePool.CLAIM_PROCESSOR_ROLE(), claimProcessor);
        weatherOracle.grantRole(weatherOracle.WEATHER_PROVIDER_ROLE(), weatherProvider);
        liquidityProvider.grantRole(liquidityProvider.PAYOUT_ROLE(), address(insurancePool));

        // Seed capital via real addLiquidity so pool limits use non-zero pool balance
        usdc.mint(admin, 1_500_000 * 1e6);
        usdc.approve(address(liquidityProvider), 1_000_000 * 1e6);
        liquidityProvider.addLiquidity(1_000_000 * 1e6);

    // Fund claimProcessor (pays premium via transferFrom in createPolicy)
    usdc.mint(claimProcessor, 200_000 * 1e6);
    // Seed some direct pool balance to satisfy payout transfers (simulate retained premiums)
    usdc.mint(address(insurancePool), 50_000 * 1e6);
    // Farmer gets metadata-only balance (not currently debited by createPolicy logic)
    usdc.mint(farmer, 50_000 * 1e6);
        vm.stopPrank();
    }

    function _approveAndCreate(uint256 premium) internal returns (uint256 policyId) {
        vm.prank(claimProcessor);
        usdc.approve(address(insurancePool), premium);
        vm.prank(claimProcessor);
        policyId = insurancePool.createPolicy(
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            COVERAGE_AMOUNT,
            premium,
            block.timestamp + 1 days,
            block.timestamp + 120 days
        );
    }

    function testCreatePolicy() public {
        uint256 policyId = _approveAndCreate(PREMIUM_AMOUNT);
        assertEq(policyId, 1);
        InsurancePool.Policy memory p = insurancePool.getPolicy(policyId);
        assertEq(p.coverageAmount, COVERAGE_AMOUNT);
        assertTrue(p.isActive);
    }

    function testCreatePolicyFailsWithInvalidParameters() public {
        vm.prank(claimProcessor); vm.expectRevert("Invalid farmer ID");
        insurancePool.createPolicy("", "+254712345678", "nairobi", "maize", COVERAGE_AMOUNT, PREMIUM_AMOUNT, block.timestamp + 1 days, block.timestamp + 120 days);

        vm.prank(claimProcessor); vm.expectRevert("Invalid coverage amount");
        insurancePool.createPolicy("farmer123", "+254712345678", "nairobi", "maize", 0, PREMIUM_AMOUNT, block.timestamp + 1 days, block.timestamp + 120 days);

        vm.prank(claimProcessor); vm.expectRevert("Invalid premium amount");
        insurancePool.createPolicy("farmer123", "+254712345678", "nairobi", "maize", COVERAGE_AMOUNT, 0, block.timestamp + 1 days, block.timestamp + 120 days);

        vm.prank(claimProcessor); vm.expectRevert("Invalid season dates");
        insurancePool.createPolicy("farmer123", "+254712345678", "nairobi", "maize", COVERAGE_AMOUNT, PREMIUM_AMOUNT, block.timestamp + 120 days, block.timestamp + 1 days);

    }

    function testProcessClaim() public {
        uint256 policyId = _approveAndCreate(PREMIUM_AMOUNT);
        // warp into season
        vm.warp(block.timestamp + 2 days);
        vm.prank(address(weatherOracle));
        bool ok = insurancePool.processClaim(policyId, "drought", 8000, keccak256("weather_data_hash"));
        assertTrue(ok);
        InsurancePool.Policy memory p = insurancePool.getPolicy(policyId);
        assertTrue(p.claimProcessed);
        assertFalse(p.isActive);
    }

    function testProcessClaimFailsForNonExistentPolicy() public {
        vm.prank(address(weatherOracle));

        vm.expectRevert("Policy does not exist");
    insurancePool.processClaim(
            999,
            "drought",
            8000,
            keccak256("weather_data_hash")
        );

    }

    function testGetFarmerPolicies() public {
        vm.startPrank(claimProcessor);
        usdc.approve(address(insurancePool), PREMIUM_AMOUNT * 2);
        uint256 policyId1 = insurancePool.createPolicy("farmer123", "+254712345678", "nairobi", "maize", COVERAGE_AMOUNT, PREMIUM_AMOUNT, block.timestamp + 1 days, block.timestamp + 120 days);
        uint256 policyId2 = insurancePool.createPolicy("farmer123", "+254712345678", "mombasa", "rice", COVERAGE_AMOUNT, PREMIUM_AMOUNT, block.timestamp + 1 days, block.timestamp + 120 days);
        vm.stopPrank();

        uint256[] memory farmerPolicies = insurancePool.getFarmerPolicies("farmer123");
        assertEq(farmerPolicies.length, 2);
        assertEq(farmerPolicies[0], policyId1);
        assertEq(farmerPolicies[1], policyId2);

    }

    function testGetLocationPolicies() public {
        vm.startPrank(claimProcessor);
        usdc.approve(address(insurancePool), PREMIUM_AMOUNT * 2);
        uint256 policyId1 = insurancePool.createPolicy("farmer123", "+254712345678", "nairobi", "maize", COVERAGE_AMOUNT, PREMIUM_AMOUNT, block.timestamp + 1 days, block.timestamp + 120 days);
        uint256 policyId2 = insurancePool.createPolicy("farmer456", "+254787654321", "nairobi", "beans", COVERAGE_AMOUNT, PREMIUM_AMOUNT, block.timestamp + 1 days, block.timestamp + 120 days);
        vm.stopPrank();

        uint256[] memory locationPolicies = insurancePool.getLocationPolicies("nairobi");
        assertEq(locationPolicies.length, 2);
        assertEq(locationPolicies[0], policyId1);
        assertEq(locationPolicies[1], policyId2);

    }

    function testGetPoolStats() public {
        _approveAndCreate(PREMIUM_AMOUNT);

        (
            uint256 totalBalance,
            uint256 activeCoverage,
            uint256 premiumsCollected,
            uint256 claimsPaid,
            uint256 availableFunds
        ) = insurancePool.getPoolStats();

        assertEq(activeCoverage, COVERAGE_AMOUNT);
        assertEq(premiumsCollected, PREMIUM_AMOUNT);
        assertEq(claimsPaid, 0);
        assertTrue(totalBalance > 0);
        assertTrue(availableFunds > 0);

    }

    function testPauseUnpause() public {
        vm.startPrank(admin);

        insurancePool.pause();
        assertTrue(insurancePool.paused());

        insurancePool.unpause();
        assertFalse(insurancePool.paused());

        vm.stopPrank();
    }

    function testEmergencyWithdraw() public {
        _approveAndCreate(PREMIUM_AMOUNT);

        uint256 poolBalance = usdc.balanceOf(address(insurancePool));
        assertTrue(poolBalance > 0);
        vm.prank(admin);
        insurancePool.pause();

        uint256 adminBalanceBefore = usdc.balanceOf(admin);
        vm.prank(admin);
        insurancePool.emergencyWithdraw(poolBalance);
        uint256 adminBalanceAfter = usdc.balanceOf(admin);

        assertEq(adminBalanceAfter - adminBalanceBefore, poolBalance);
        assertEq(usdc.balanceOf(address(insurancePool)), 0);

    }

    function testOnlyAuthorizedCanCreatePolicy() public {
        vm.expectRevert();
        vm.prank(farmer);
        insurancePool.createPolicy(
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            COVERAGE_AMOUNT,
            PREMIUM_AMOUNT,
            block.timestamp + 1 days,
            block.timestamp + 120 days
        );
    }

    function testOnlyWeatherOracleCanProcessClaim() public {
        vm.expectRevert();
        vm.prank(farmer);
        insurancePool.processClaim(1, "drought", 8000, keccak256("weather_data_hash"));
    }
}
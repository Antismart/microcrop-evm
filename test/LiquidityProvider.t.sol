// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/LiquidityProvider.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockUSDC is ERC20 {
    constructor() ERC20("USD Coin", "USDC") {
        _mint(msg.sender, 1000000 * 10**6);
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }

    function decimals() public pure override returns (uint8) {
        return 6;
    }
}

contract LiquidityProviderTest is Test {
    LiquidityProvider public liquidityProvider;
    MockUSDC public usdc;

    address public admin = address(0x1);
    address public lpProvider1 = address(0x2);
    address public lpProvider2 = address(0x3);
    address public payoutRequester = address(0x4);

    uint256 constant INITIAL_LIQUIDITY = 100000 * 1e6; // 100k USDC
    uint256 constant BASE_YIELD_RATE = 1200; // 12% APY

    function setUp() public {
        vm.startPrank(admin);

        usdc = new MockUSDC();
        liquidityProvider = new LiquidityProvider(
            address(usdc),
            BASE_YIELD_RATE,
            block.timestamp + 180 days
        );

        liquidityProvider.grantRole(liquidityProvider.PAYOUT_ROLE(), payoutRequester);

        // Setup LP providers with USDC
        usdc.mint(lpProvider1, INITIAL_LIQUIDITY);
        usdc.mint(lpProvider2, INITIAL_LIQUIDITY);

        vm.stopPrank();
    }

    function testAddLiquidity() public {
        vm.startPrank(lpProvider1);

        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        uint256 lpTokens = liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);

        assertEq(lpTokens, INITIAL_LIQUIDITY); // 1:1 ratio for first deposit
        assertEq(liquidityProvider.getLPTokenBalance(lpProvider1), INITIAL_LIQUIDITY);
        assertEq(liquidityProvider.getTotalLiquidity(), INITIAL_LIQUIDITY);
        assertEq(liquidityProvider.getTotalLPTokens(), INITIAL_LIQUIDITY);

        vm.stopPrank();
    }

    function testAddLiquidityFailsWithInsufficientAmount() public {
        vm.startPrank(lpProvider1);

        uint256 belowMinimum = 500 * 1e6; // Below 1000 USDC minimum
        usdc.approve(address(liquidityProvider), belowMinimum);

        vm.expectRevert("Below minimum liquidity");
        liquidityProvider.addLiquidity(belowMinimum);

        vm.stopPrank();
    }

    function testSecondProviderGetsCorrectLPTokens() public {
        // First provider adds liquidity
        vm.startPrank(lpProvider1);
        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);
        vm.stopPrank();

        // Second provider adds same amount
        vm.startPrank(lpProvider2);
        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        uint256 lpTokens2 = liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);

        assertEq(lpTokens2, INITIAL_LIQUIDITY); // Should get same amount since pool doubled
        assertEq(liquidityProvider.getTotalLiquidity(), INITIAL_LIQUIDITY * 2);
        assertEq(liquidityProvider.getTotalLPTokens(), INITIAL_LIQUIDITY * 2);

        vm.stopPrank();
    }

    function testRemoveLiquidityBeforeLockPeriod() public {
        vm.startPrank(lpProvider1);

        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        uint256 lpTokens = liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);

        vm.expectRevert("Liquidity locked for season");
        liquidityProvider.removeLiquidity(lpTokens);

        vm.stopPrank();
    }

    function testRemoveLiquidityAfterLockPeriod() public {
        vm.startPrank(lpProvider1);

        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        uint256 lpTokens = liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);

        // Fast forward past lock period
        vm.warp(block.timestamp + 181 days);

        uint256 balanceBefore = usdc.balanceOf(lpProvider1);
        uint256 usdcAmount = liquidityProvider.removeLiquidity(lpTokens);

        assertEq(usdcAmount, INITIAL_LIQUIDITY);
        assertEq(usdc.balanceOf(lpProvider1) - balanceBefore, INITIAL_LIQUIDITY);
        assertEq(liquidityProvider.getLPTokenBalance(lpProvider1), 0);

        vm.stopPrank();
    }

    function testCalculateYield() public {
        vm.startPrank(lpProvider1);

        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);

        // Fast forward 365 days
        vm.warp(block.timestamp + 365 days);

        uint256 expectedYield = (INITIAL_LIQUIDITY * BASE_YIELD_RATE) / 10000; // 12% of liquidity
        uint256 actualYield = liquidityProvider.calculateYield(lpProvider1);

        assertApproxEqRel(actualYield, expectedYield, 1e16); // Within 1% tolerance

        vm.stopPrank();
    }

    function testClaimRewards() public {
        vm.startPrank(lpProvider1);

        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);

        // Fast forward 365 days
        vm.warp(block.timestamp + 365 days);

        uint256 balanceBefore = usdc.balanceOf(lpProvider1);
        uint256 rewards = liquidityProvider.claimRewards();
        uint256 balanceAfter = usdc.balanceOf(lpProvider1);

        assertTrue(rewards > 0);
        assertEq(balanceAfter - balanceBefore, rewards);

        // Check that rewards can't be claimed again immediately
        uint256 secondRewards = liquidityProvider.calculateYield(lpProvider1);
        assertEq(secondRewards, 0);

        vm.stopPrank();
    }

    function testRequestPayout() public {
        // First, add liquidity to the pool
        vm.startPrank(lpProvider1);
        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);
        vm.stopPrank();

        vm.startPrank(payoutRequester);

        uint256 payoutAmount = 10000 * 1e6; // 10k USDC
        uint256 balanceBefore = usdc.balanceOf(payoutRequester);

        bool success = liquidityProvider.requestPayout(payoutAmount);

        assertTrue(success);
        uint256 balanceAfter = usdc.balanceOf(payoutRequester);
        assertEq(balanceAfter - balanceBefore, payoutAmount);

        vm.stopPrank();
    }

    function testRequestPayoutFailsForUnauthorized() public {
        vm.startPrank(address(0x999)); // Unauthorized address

        vm.expectRevert();
        liquidityProvider.requestPayout(10000 * 1e6);

        vm.stopPrank();
    }

    function testGetLiquidityProviderInfo() public {
        vm.startPrank(lpProvider1);

        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);

        (
            uint256 liquidityProvided,
            uint256 lpTokensOwned,
            uint256 pendingRewards,
            uint256 seasonLockEnd,
            uint256 totalRewardsEarned
        ) = liquidityProvider.getLiquidityProviderInfo(lpProvider1);

        assertEq(liquidityProvided, INITIAL_LIQUIDITY);
        assertEq(lpTokensOwned, INITIAL_LIQUIDITY);
        assertEq(pendingRewards, 0); // No time passed
        assertTrue(seasonLockEnd > block.timestamp);
        assertEq(totalRewardsEarned, 0);

        vm.stopPrank();
    }

    function testUpdateSeasonParameters() public {
        vm.startPrank(admin);

        uint256 newSeasonEnd = block.timestamp + 365 days;
        uint256 newBaseYield = 1500; // 15%
        uint256 newPerformanceBonus = 300; // 3%

        liquidityProvider.updateSeasonParameters(
            newSeasonEnd,
            newBaseYield,
            newPerformanceBonus
        );

        (,,,uint256 currentYieldRate,,) = liquidityProvider.getPoolStats();
        assertEq(currentYieldRate, newBaseYield + newPerformanceBonus);

        vm.stopPrank();
    }

    function testUpdateSeasonParametersFailsWithInvalidData() public {
        vm.startPrank(admin);

        // Ensure current timestamp safely above 1 days to avoid underflow when subtracting later
        if (block.timestamp < 2 days) {
            vm.warp(2 days);
        }

        // Use future base for subsequent invalid param checks then test past date last to avoid underflow side-effects
        uint256 futureEnd = block.timestamp + 365 days;

        // Test base yield too high
        vm.expectRevert("Base yield rate too high");
        liquidityProvider.updateSeasonParameters(
            futureEnd,
            5001, // > 50%
            300
        );

        // Test performance bonus too high
        vm.expectRevert("Performance bonus too high");
        liquidityProvider.updateSeasonParameters(
            futureEnd,
            1200,
            2001 // > 20%
        );

        // Finally test season end in past
        vm.expectRevert("Season end must be in future");
        liquidityProvider.updateSeasonParameters(
            block.timestamp - 1 days,
            1200,
            300
        );

        vm.stopPrank();
    }

    function testCalculateLPTokenValue() public {
        vm.startPrank(lpProvider1);

        // Initially, LP token value should be 1 USDC
        uint256 initialValue = liquidityProvider.calculateLPTokenValue();
        assertEq(initialValue, 1e6 * 1e18 / 1e18); // 1 USDC

        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);

        // After adding liquidity, value should still be close to 1 USDC
        uint256 valueAfterDeposit = liquidityProvider.calculateLPTokenValue();
        assertApproxEqRel(valueAfterDeposit, 1e18, 1e16); // Within 1%

        vm.stopPrank();
    }

    function testBatchClaimRewards() public {
        // Setup two providers
        vm.startPrank(lpProvider1);
        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);
        vm.stopPrank();

        vm.startPrank(lpProvider2);
        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);
        vm.stopPrank();

        // Fast forward to generate rewards
        vm.warp(block.timestamp + 365 days);

        address[] memory providers = new address[](2);
        providers[0] = lpProvider1;
        providers[1] = lpProvider2;

        vm.startPrank(admin);
        uint256 totalRewards = liquidityProvider.batchClaimRewards(providers);
        assertTrue(totalRewards > 0);
        vm.stopPrank();
    }

    function testPauseUnpause() public {
        vm.startPrank(admin);

        liquidityProvider.pause();
        assertTrue(liquidityProvider.paused());

        vm.startPrank(lpProvider1);
        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);

    // Expect custom OZ Pausable error selector EnforcedPause()
    vm.expectRevert();
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);

        vm.startPrank(admin);
        liquidityProvider.unpause();
        assertFalse(liquidityProvider.paused());

        vm.startPrank(lpProvider1);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY); // Should work now

        vm.stopPrank();
    }

    function testEmergencyWithdraw() public {
        vm.startPrank(lpProvider1);
        usdc.approve(address(liquidityProvider), INITIAL_LIQUIDITY);
        liquidityProvider.addLiquidity(INITIAL_LIQUIDITY);
        vm.stopPrank();

        uint256 poolBalance = usdc.balanceOf(address(liquidityProvider));

        vm.startPrank(admin);
        liquidityProvider.pause();

        uint256 adminBalanceBefore = usdc.balanceOf(admin);
        liquidityProvider.emergencyWithdraw();
        uint256 adminBalanceAfter = usdc.balanceOf(admin);

        assertEq(adminBalanceAfter - adminBalanceBefore, poolBalance);
        assertEq(usdc.balanceOf(address(liquidityProvider)), 0);

        vm.stopPrank();
    }
}
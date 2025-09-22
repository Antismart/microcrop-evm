// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "./interfaces/ILiquidityProvider.sol";

contract MicrocropLPToken is ERC20, AccessControl {
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant BURNER_ROLE = keccak256("BURNER_ROLE");

    error TransfersDisabled();
    event NonTransferableAttempt(address indexed from, address indexed to, uint256 amount);

    constructor() ERC20("Microcrop LP Token", "mcLP") {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
    }

    function mint(address to, uint256 amount) external onlyRole(MINTER_ROLE) {
        _mint(to, amount);
    }

    function burn(address from, uint256 amount) external onlyRole(BURNER_ROLE) {
        _burn(from, amount);
    }

    // Override the ERC20 internal hook to disable arbitrary transfers; only mint (from==0)
    // and burn (to==0) are permitted. This enforces that LP positions remain bound to
    // the original provider identity tracked in LiquidityProvider.liquidityProviders mapping.
    function _update(address from, address to, uint256 value) internal override {
        // Allow mint
        if (from == address(0)) {
            super._update(from, to, value);
            return;
        }
        // Allow burn
        if (to == address(0)) {
            super._update(from, to, value);
            return;
        }
        // Block regular transfers
        emit NonTransferableAttempt(from, to, value);
        revert TransfersDisabled();
    }
}

contract LiquidityProvider is ILiquidityProvider, AccessControl, ReentrancyGuard, Pausable {
    using SafeERC20 for IERC20;

    bytes32 public constant POOL_MANAGER_ROLE = keccak256("POOL_MANAGER_ROLE");
    bytes32 public constant PAYOUT_ROLE = keccak256("PAYOUT_ROLE");

    IERC20 public immutable USDC;
    MicrocropLPToken public immutable lpToken;

    struct LiquidityProviderData {
        uint256 liquidityProvided;
        uint256 lpTokensOwned;
        uint256 lastRewardClaim;
        uint256 seasonLockEnd;
        uint256 totalRewardsEarned;
    }

    mapping(address => LiquidityProviderData) public liquidityProviders;
    uint256 public totalLiquidity;
    uint256 public totalLPTokens;
    uint256 public totalRewardsDistributed;
    uint256 public currentSeasonEnd;
    uint256 public baseYieldRate; // Basis points per year
    uint256 public performanceBonus; // Additional basis points for good seasons

    uint256 public constant MIN_LIQUIDITY = 1000 * 1e6; // 1000 USDC minimum
    uint256 public constant SEASON_LOCK_PERIOD = 180 days; // 6 months
    uint256 public constant BASIS_POINTS = 10000;
    uint256 public constant SECONDS_PER_YEAR = 365 days;

    event LiquidityAdded(address indexed provider, uint256 usdcAmount, uint256 lpTokens);
    event LiquidityRemoved(address indexed provider, uint256 lpTokens, uint256 usdcAmount);
    event RewardsClaimed(address indexed provider, uint256 amount);
    event PayoutRequested(address indexed requestor, uint256 amount);
    event SeasonParametersUpdated(uint256 newSeasonEnd, uint256 baseYield, uint256 bonus);

    constructor(
        address _usdc,
        uint256 _baseYieldRate,
        uint256 _currentSeasonEnd
    ) {
        USDC = IERC20(_usdc);
        lpToken = new MicrocropLPToken();
        baseYieldRate = _baseYieldRate; // e.g., 1200 = 12% APY
        currentSeasonEnd = _currentSeasonEnd;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(POOL_MANAGER_ROLE, msg.sender);

        // Grant roles to the LP token
        lpToken.grantRole(lpToken.MINTER_ROLE(), address(this));
        lpToken.grantRole(lpToken.BURNER_ROLE(), address(this));
    }

    function addLiquidity(uint256 usdcAmount)
        external
        nonReentrant
        whenNotPaused
        returns (uint256 lpTokensToMint)
    {
        require(usdcAmount >= MIN_LIQUIDITY, "Below minimum liquidity");

        uint256 balanceBefore = USDC.balanceOf(address(this));
        USDC.safeTransferFrom(msg.sender, address(this), usdcAmount);
        uint256 actualAmount = USDC.balanceOf(address(this)) - balanceBefore;

        if (totalLPTokens == 0) {
            lpTokensToMint = actualAmount;
        } else {
            lpTokensToMint = (actualAmount * totalLPTokens) / totalLiquidity;
        }

        require(lpTokensToMint > 0, "No LP tokens to mint");

        LiquidityProviderData storage provider = liquidityProviders[msg.sender];

        if (provider.liquidityProvided == 0) {
            provider.lastRewardClaim = block.timestamp;
        }

        provider.liquidityProvided += actualAmount;
        provider.lpTokensOwned += lpTokensToMint;
        provider.seasonLockEnd = block.timestamp + SEASON_LOCK_PERIOD;

        totalLiquidity += actualAmount;
        totalLPTokens += lpTokensToMint;

        lpToken.mint(msg.sender, lpTokensToMint);

        emit LiquidityAdded(msg.sender, actualAmount, lpTokensToMint);
        return lpTokensToMint;
    }

    function removeLiquidity(uint256 lpTokensToRemove)
        external
        nonReentrant
        returns (uint256 usdcAmount)
    {
        require(lpTokensToRemove > 0, "Invalid LP token amount");
        require(lpToken.balanceOf(msg.sender) >= lpTokensToRemove, "Insufficient LP tokens");

        LiquidityProviderData storage provider = liquidityProviders[msg.sender];
        require(provider.lpTokensOwned >= lpTokensToRemove, "Insufficient owned LP tokens");
        require(block.timestamp >= provider.seasonLockEnd, "Liquidity locked for season");

        usdcAmount = (lpTokensToRemove * totalLiquidity) / totalLPTokens;
        require(usdcAmount > 0, "No USDC to withdraw");
        require(USDC.balanceOf(address(this)) >= usdcAmount, "Insufficient pool balance");

        provider.liquidityProvided -= (provider.liquidityProvided * lpTokensToRemove) / provider.lpTokensOwned;
        provider.lpTokensOwned -= lpTokensToRemove;

        totalLiquidity -= usdcAmount;
        totalLPTokens -= lpTokensToRemove;

        lpToken.burn(msg.sender, lpTokensToRemove);
        USDC.safeTransfer(msg.sender, usdcAmount);

        emit LiquidityRemoved(msg.sender, lpTokensToRemove, usdcAmount);
        return usdcAmount;
    }

    function calculateYield(address lpProvider) external view returns (uint256 yield) {
        LiquidityProviderData storage provider = liquidityProviders[lpProvider];
        if (provider.liquidityProvided == 0) return 0;

        uint256 timeElapsed = block.timestamp - provider.lastRewardClaim;
        uint256 effectiveYieldRate = baseYieldRate + performanceBonus;

        yield = (provider.liquidityProvided * effectiveYieldRate * timeElapsed) /
                (BASIS_POINTS * SECONDS_PER_YEAR);

        return yield;
    }

    function claimRewards() external nonReentrant returns (uint256 rewards) {
        rewards = this.calculateYield(msg.sender);
        require(rewards > 0, "No rewards to claim");
        require(USDC.balanceOf(address(this)) >= rewards, "Insufficient pool balance for rewards");

        LiquidityProviderData storage provider = liquidityProviders[msg.sender];
        provider.lastRewardClaim = block.timestamp;
        provider.totalRewardsEarned += rewards;
        totalRewardsDistributed += rewards;

        USDC.safeTransfer(msg.sender, rewards);

        emit RewardsClaimed(msg.sender, rewards);
        return rewards;
    }

    function requestPayout(uint256 amount)
        external
        onlyRole(PAYOUT_ROLE)
        nonReentrant
        returns (bool)
    {
        require(amount > 0, "Invalid payout amount");
        require(USDC.balanceOf(address(this)) >= amount, "Insufficient pool balance");

        USDC.safeTransfer(msg.sender, amount);

        emit PayoutRequested(msg.sender, amount);
        return true;
    }

    function getTotalLiquidity() external view returns (uint256) {
        return totalLiquidity;
    }

    function getAvailableLiquidity() external view returns (uint256) {
        return USDC.balanceOf(address(this));
    }

    function getLPTokenBalance(address provider) external view returns (uint256) {
        return lpToken.balanceOf(provider);
    }

    function getTotalLPTokens() external view returns (uint256) {
        return totalLPTokens;
    }

    function getLiquidityProviderInfo(address provider)
        external
        view
        returns (
            uint256 liquidityProvided,
            uint256 lpTokensOwned,
            uint256 pendingRewards,
            uint256 seasonLockEnd,
            uint256 totalRewardsEarned
        )
    {
        LiquidityProviderData storage lp = liquidityProviders[provider];
        return (
            lp.liquidityProvided,
            lp.lpTokensOwned,
            this.calculateYield(provider),
            lp.seasonLockEnd,
            lp.totalRewardsEarned
        );
    }

    function updateSeasonParameters(
        uint256 _newSeasonEnd,
        uint256 _baseYieldRate,
        uint256 _performanceBonus
    ) external onlyRole(POOL_MANAGER_ROLE) {
        require(_newSeasonEnd > block.timestamp, "Season end must be in future");
        require(_baseYieldRate <= 5000, "Base yield rate too high"); // Max 50%
        require(_performanceBonus <= 2000, "Performance bonus too high"); // Max 20%

        currentSeasonEnd = _newSeasonEnd;
        baseYieldRate = _baseYieldRate;
        performanceBonus = _performanceBonus;

        emit SeasonParametersUpdated(_newSeasonEnd, _baseYieldRate, _performanceBonus);
    }

    function emergencyWithdraw() external onlyRole(DEFAULT_ADMIN_ROLE) whenPaused {
        uint256 balance = USDC.balanceOf(address(this));
        if (balance > 0) {
            USDC.safeTransfer(msg.sender, balance);
        }
    }

    function pause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }

    function getPoolStats()
        external
        view
        returns (
            uint256 _totalLiquidity,
            uint256 _totalLPTokens,
            uint256 _totalRewardsDistributed,
            uint256 _currentYieldRate,
            uint256 _availableBalance,
            uint256 _seasonEndTime
        )
    {
        return (
            totalLiquidity,
            totalLPTokens,
            totalRewardsDistributed,
            baseYieldRate + performanceBonus,
            USDC.balanceOf(address(this)),
            currentSeasonEnd
        );
    }

    function calculateLPTokenValue() external view returns (uint256 valuePerToken) {
        if (totalLPTokens == 0) return 1e6; // 1 USDC per token initially
        return (totalLiquidity * 1e18) / totalLPTokens; // 18 decimals for precision
    }

    function batchClaimRewards(address[] calldata providers)
        external
        onlyRole(POOL_MANAGER_ROLE)
        returns (uint256 totalRewards)
    {
        for (uint256 i = 0; i < providers.length; i++) {
            address provider = providers[i];
            uint256 rewards = this.calculateYield(provider);

            if (rewards > 0 && USDC.balanceOf(address(this)) >= rewards) {
                LiquidityProviderData storage lp = liquidityProviders[provider];
                lp.lastRewardClaim = block.timestamp;
                lp.totalRewardsEarned += rewards;
                totalRewardsDistributed += rewards;
                totalRewards += rewards;

                USDC.safeTransfer(provider, rewards);
                emit RewardsClaimed(provider, rewards);
            }
        }

        return totalRewards;
    }
}
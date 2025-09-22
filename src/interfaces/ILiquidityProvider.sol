// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface ILiquidityProvider {
    function addLiquidity(uint256 usdcAmount) external returns (uint256 lpTokens);

    function removeLiquidity(uint256 lpTokens) external returns (uint256 usdcAmount);

    function calculateYield(address lpProvider) external view returns (uint256 yield);

    function claimRewards() external returns (uint256 rewards);

    function getTotalLiquidity() external view returns (uint256);

    function getAvailableLiquidity() external view returns (uint256);

    function requestPayout(uint256 amount) external returns (bool);

    function getLPTokenBalance(address provider) external view returns (uint256);

    function getTotalLPTokens() external view returns (uint256);
}
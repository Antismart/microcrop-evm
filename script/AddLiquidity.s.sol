// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/LiquidityProvider.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract AddLiquidityScript is Script {
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        address liquidityProviderAddr = vm.envAddress("LIQUIDITY_PROVIDER");
        address usdcAddr = vm.envAddress("USDC");
        uint256 liquidityAmount = vm.envUint("LIQUIDITY_AMOUNT"); // Amount in USDC (6 decimals)

        console.log("Adding initial liquidity to pool...");
        console.log("Amount:", liquidityAmount / 1e6, "USDC");

        vm.startBroadcast(privateKey);

        IERC20 usdc = IERC20(usdcAddr);
        LiquidityProvider liquidityProvider = LiquidityProvider(liquidityProviderAddr);

        // Check balance
        uint256 balance = usdc.balanceOf(msg.sender);
        require(balance >= liquidityAmount, "Insufficient USDC balance");

        // Approve and add liquidity
        usdc.approve(address(liquidityProvider), liquidityAmount);
        uint256 lpTokens = liquidityProvider.addLiquidity(liquidityAmount);

        vm.stopBroadcast();

        console.log("Liquidity added successfully!");
        console.log("LP Tokens received:", lpTokens);
        console.log("Total pool liquidity:", liquidityProvider.getTotalLiquidity() / 1e6, "USDC");
    }
}
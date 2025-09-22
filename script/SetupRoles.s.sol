// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/InsurancePool.sol";
import "../src/WeatherOracle.sol";
import "../src/LiquidityProvider.sol";
import "../src/PolicyNFT.sol";

contract SetupRolesScript is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");

        // Load contract addresses from environment
        address weatherOracleAddr = vm.envAddress("WEATHER_ORACLE");
        address liquidityProviderAddr = vm.envAddress("LIQUIDITY_PROVIDER");
        address policyNFTAddr = vm.envAddress("POLICY_NFT");
        address insurancePoolAddr = vm.envAddress("INSURANCE_POOL");

        // Backend service addresses
        address backendWeatherService = vm.envAddress("BACKEND_WEATHER_SERVICE");
        address backendClaimProcessor = vm.envAddress("BACKEND_CLAIM_PROCESSOR");

        console.log("Setting up roles for production deployment...");

        vm.startBroadcast(deployerPrivateKey);

        WeatherOracle weatherOracle = WeatherOracle(weatherOracleAddr);
        InsurancePool insurancePool = InsurancePool(insurancePoolAddr);
        LiquidityProvider liquidityProvider = LiquidityProvider(liquidityProviderAddr);
        PolicyNFT policyNFT = PolicyNFT(policyNFTAddr);

        // Grant roles to backend services
        console.log("Granting WEATHER_PROVIDER_ROLE to backend service...");
        weatherOracle.grantRole(weatherOracle.WEATHER_PROVIDER_ROLE(), backendWeatherService);

        console.log("Granting CLAIM_PROCESSOR_ROLE to backend service...");
        insurancePool.grantRole(insurancePool.CLAIM_PROCESSOR_ROLE(), backendClaimProcessor);

        console.log("Granting MINTER_ROLE to backend service for NFTs...");
        policyNFT.grantRole(policyNFT.MINTER_ROLE(), backendClaimProcessor);

        console.log("Granting UPDATER_ROLE to backend service for NFTs...");
        policyNFT.grantRole(policyNFT.UPDATER_ROLE(), backendClaimProcessor);

        vm.stopBroadcast();

        console.log("Roles setup complete!");
        console.log("Backend weather service:", backendWeatherService);
        console.log("Backend claim processor:", backendClaimProcessor);
    }
}
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../src/InsurancePool.sol";
import "../src/WeatherOracle.sol";
import "../src/LiquidityProvider.sol";
import "../src/PolicyNFT.sol";

contract DeployScript is Script {
    // Base Mainnet USDC address
    address constant USDC_BASE = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;

    // Deployment parameters
    uint256 constant BASE_YIELD_RATE = 1200; // 12% APY
    uint256 constant INITIAL_SEASON_END = 180 days; // 6 months from deployment
    string constant BASE_IMAGE_URI = "https://microcrop.io/nft/images";

    function run() external {
        address deployer = msg.sender;

        console.log("Deploying to Base Mainnet...");
        console.log("Deployer address:", deployer);
        console.log("USDC address:", USDC_BASE);

        vm.startBroadcast();

        // Deploy WeatherOracle first (needs insurance pool address later)
        console.log("Deploying WeatherOracle...");
        WeatherOracle weatherOracle = new WeatherOracle(address(0));
        console.log("WeatherOracle deployed at:", address(weatherOracle));

        // Deploy LiquidityProvider
        console.log("Deploying LiquidityProvider...");
        LiquidityProvider liquidityProvider = new LiquidityProvider(
            USDC_BASE,
            BASE_YIELD_RATE,
            block.timestamp + INITIAL_SEASON_END
        );
        console.log("LiquidityProvider deployed at:", address(liquidityProvider));

        // Deploy PolicyNFT
        console.log("Deploying PolicyNFT...");
        PolicyNFT policyNFT = new PolicyNFT(BASE_IMAGE_URI);
        console.log("PolicyNFT deployed at:", address(policyNFT));

        // Deploy InsurancePool
        console.log("Deploying InsurancePool...");
        InsurancePool insurancePool = new InsurancePool(
            USDC_BASE,
            address(weatherOracle),
            address(liquidityProvider)
        );
        console.log("InsurancePool deployed at:", address(insurancePool));

        // Update WeatherOracle with InsurancePool address
        console.log("Updating WeatherOracle with InsurancePool address...");
        weatherOracle.setInsurancePool(address(insurancePool));

        // Setup roles
        console.log("Setting up roles...");

        // WeatherOracle roles
        weatherOracle.grantRole(weatherOracle.WEATHER_PROVIDER_ROLE(), deployer);
        weatherOracle.grantRole(weatherOracle.TRIGGER_PROCESSOR_ROLE(), deployer);

        // InsurancePool roles
        insurancePool.grantRole(insurancePool.WEATHER_ORACLE_ROLE(), address(weatherOracle));
        insurancePool.grantRole(insurancePool.CLAIM_PROCESSOR_ROLE(), deployer);
        insurancePool.grantRole(insurancePool.POOL_MANAGER_ROLE(), deployer);

        // LiquidityProvider roles
        liquidityProvider.grantRole(liquidityProvider.PAYOUT_ROLE(), address(insurancePool));

        // PolicyNFT roles
        policyNFT.grantRole(policyNFT.MINTER_ROLE(), deployer);
        policyNFT.grantRole(policyNFT.UPDATER_ROLE(), deployer);

        vm.stopBroadcast();

        console.log("\n=== DEPLOYMENT COMPLETE ===");
        console.log("Network: Base Mainnet (Chain ID: 8453)");
        console.log("USDC Token:", USDC_BASE);
        console.log("WeatherOracle:", address(weatherOracle));
        console.log("LiquidityProvider:", address(liquidityProvider));
        console.log("PolicyNFT:", address(policyNFT));
        console.log("InsurancePool:", address(insurancePool));
        console.log("\nBase Yield Rate:", BASE_YIELD_RATE / 100, "% APY");
        console.log("Initial Season End:", (block.timestamp + INITIAL_SEASON_END));
        console.log("Deployer has admin roles on all contracts");

        console.log("\n=== NEXT STEPS ===");
        console.log("1. Add backend service to WEATHER_PROVIDER_ROLE on WeatherOracle");
        console.log("2. Add backend service to CLAIM_PROCESSOR_ROLE on InsurancePool");
        console.log("3. Fund LiquidityProvider with initial liquidity");
        console.log("4. Configure weather monitoring parameters");
        console.log("5. Test policy creation and claim processing");

        // Save addresses to file for backend integration
        string memory addresses = string(abi.encodePacked(
            "WEATHER_ORACLE=", vm.toString(address(weatherOracle)), "\n",
            "LIQUIDITY_PROVIDER=", vm.toString(address(liquidityProvider)), "\n",
            "POLICY_NFT=", vm.toString(address(policyNFT)), "\n",
            "INSURANCE_POOL=", vm.toString(address(insurancePool)), "\n",
            "USDC=", vm.toString(USDC_BASE), "\n"
        ));

        vm.writeFile("deployed-addresses.env", addresses);
        console.log("Addresses saved to deployed-addresses.env");
    }
}
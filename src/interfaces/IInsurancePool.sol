// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface IInsurancePool {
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

    function createPolicy(
        string memory farmerId,
        string memory farmerPhone,
        string memory location,
        string memory cropType,
        uint256 coverageAmount,
        uint256 premium,
        uint256 seasonStartDate,
        uint256 seasonEndDate
    ) external returns (uint256 policyId);

    function processClaim(
        uint256 policyId,
        string memory triggerCondition,
        uint256 payoutPercentage,
        bytes32 weatherDataHash
    ) external returns (bool);

    function getPolicy(uint256 policyId) external view returns (Policy memory);

    function getFarmerPolicies(string memory farmerId) external view returns (uint256[] memory);

    function getLocationPolicies(string memory location) external view returns (uint256[] memory);

    function getPoolStats() external view returns (
        uint256 totalBalance,
        uint256 activeCoverage,
        uint256 premiumsCollected,
        uint256 claimsPaid,
        uint256 availableFunds
    );
}
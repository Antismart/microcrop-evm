// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface IWeatherOracle {
    struct WeatherReading {
        string location;
        uint256 timestamp;
        int256 temperature;
        uint256 rainfall;
        uint256 humidity;
        uint256 windSpeed;
        string source;
        bytes32 dataHash;
    }

    struct TriggerCondition {
        string conditionType;
        uint256 threshold;
        uint256 duration;
        bool requiresConsecutive;
        uint256 payoutPercentage;
    }

    function submitWeatherData(
        string memory location,
        int256 temperature,
        uint256 rainfall,
        uint256 humidity,
        uint256 windSpeed,
        string memory source
    ) external;

    function checkTriggerConditions(
        string memory location,
        uint256 policyId
    ) external view returns (
        bool triggered,
        string memory conditionType,
        uint256 payoutPercentage
    );

    function getRainfallSum(
        string memory location,
        uint256 daysCount
    ) external view returns (uint256 totalRainfall);

    function checkConsecutiveDays(
        string memory location,
        int256 threshold,
        bool above,
        uint256 requiredDays
    ) external view returns (bool met);

    function getWeatherData(
        string memory location,
        uint256 fromTimestamp,
        uint256 toTimestamp
    ) external view returns (WeatherReading[] memory);

    function getLatestWeatherReading(string memory location)
        external
        view
        returns (WeatherReading memory);
}
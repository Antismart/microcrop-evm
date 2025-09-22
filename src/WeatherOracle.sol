// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "./interfaces/IWeatherOracle.sol";
import "./interfaces/IInsurancePool.sol";

contract WeatherOracle is IWeatherOracle, AccessControl, ReentrancyGuard {
    bytes32 public constant WEATHER_PROVIDER_ROLE = keccak256("WEATHER_PROVIDER_ROLE");
    bytes32 public constant TRIGGER_PROCESSOR_ROLE = keccak256("TRIGGER_PROCESSOR_ROLE");


    mapping(string => WeatherReading[]) public locationWeatherData;
    mapping(string => mapping(uint256 => uint256)) public dailyRainfall; // location => day => rainfall
    mapping(string => TriggerCondition[]) public triggerConditions;

    IInsurancePool public insurancePool;

    uint256 public constant DROUGHT_THRESHOLD = 1000; // 10.00mm scaled by 100
    uint256 public constant DROUGHT_PERIOD = 7 days;
    int256 public constant HEAT_THRESHOLD = 3500; // 35.00°C scaled by 100
    uint256 public constant HEAT_CONSECUTIVE_DAYS = 3;
    uint256 public constant FLOOD_THRESHOLD = 10000; // 100.00mm scaled by 100
    uint256 public constant FLOOD_PERIOD = 1 days;

    event WeatherDataReceived(
        string indexed location,
        uint256 timestamp,
        int256 temperature,
        uint256 rainfall
    );

    event TriggerConditionMet(
        string indexed location,
        string conditionType,
        uint256 timestamp,
        uint256 payoutPercentage
    );

    constructor(address _insurancePool) {
        insurancePool = IInsurancePool(_insurancePool);
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(WEATHER_PROVIDER_ROLE, msg.sender);
        _grantRole(TRIGGER_PROCESSOR_ROLE, msg.sender);

        _initializeDefaultTriggerConditions();
    }

    function submitWeatherData(
        string memory location,
        int256 temperature,
        uint256 rainfall,
        uint256 humidity,
        uint256 windSpeed,
        string memory source
    ) external onlyRole(WEATHER_PROVIDER_ROLE) {
        require(bytes(location).length > 0, "Invalid location");
        require(bytes(source).length > 0, "Invalid source");

        bytes32 dataHash = keccak256(
            abi.encodePacked(
                location,
                block.timestamp,
                temperature,
                rainfall,
                humidity,
                windSpeed,
                source
            )
        );

        WeatherReading memory reading = WeatherReading({
            location: location,
            timestamp: block.timestamp,
            temperature: temperature,
            rainfall: rainfall,
            humidity: humidity,
            windSpeed: windSpeed,
            source: source,
            dataHash: dataHash
        });

        locationWeatherData[location].push(reading);

        uint256 currentDay = block.timestamp / 1 days;
        dailyRainfall[location][currentDay] += rainfall;

        emit WeatherDataReceived(location, block.timestamp, temperature, rainfall);
    }

    function checkTriggerConditions(
        string memory location,
        uint256 policyId
    ) external view returns (
        bool triggered,
        string memory conditionType,
        uint256 payoutPercentage
    ) {
        (uint256 policyStart, uint256 policyEnd) = _getPolicyDates(policyId);

        if (_checkDroughtCondition(location, policyStart, policyEnd)) {
            return (true, "drought", 8000); // 80% payout
        }

        if (_checkExtremeHeatCondition(location, policyStart, policyEnd)) {
            return (true, "extreme_heat", 6000); // 60% payout
        }

        if (_checkFloodCondition(location, policyStart, policyEnd)) {
            return (true, "flood", 7000); // 70% payout
        }

        return (false, "", 0);
    }

    function _checkDroughtCondition(
        string memory location,
        uint256 policyStart,
        uint256 policyEnd
    ) internal view returns (bool) {
        if (policyStart == 0 || policyEnd == 0) return false;

        uint256 currentDay = policyStart / 1 days;
        uint256 endDay = policyEnd / 1 days;

        while (currentDay + 7 <= endDay) {
            uint256 weeklyRainfall = 0;

            for (uint256 i = 0; i < 7; i++) {
                weeklyRainfall += dailyRainfall[location][currentDay + i];
            }

            if (weeklyRainfall < DROUGHT_THRESHOLD) {
                return true;
            }

            currentDay += 1;
        }

        return false;
    }

    function _checkExtremeHeatCondition(
        string memory location,
        uint256 policyStart,
        uint256 policyEnd
    ) internal view returns (bool) {
        if (policyStart == 0 || policyEnd == 0) return false;

        WeatherReading[] storage readings = locationWeatherData[location];
        uint256 consecutiveDays = 0;
        uint256 lastDay = 0;

        for (uint256 i = 0; i < readings.length; i++) {
            WeatherReading storage reading = readings[i];

            if (reading.timestamp < policyStart || reading.timestamp > policyEnd) {
                continue;
            }

            uint256 currentDay = reading.timestamp / 1 days;

            if (reading.temperature > HEAT_THRESHOLD) {
                if (currentDay == lastDay + 1 || lastDay == 0) {
                    consecutiveDays++;
                    if (consecutiveDays >= HEAT_CONSECUTIVE_DAYS) {
                        return true;
                    }
                } else {
                    consecutiveDays = 1;
                }
                lastDay = currentDay;
            } else {
                consecutiveDays = 0;
                lastDay = 0;
            }
        }

        return false;
    }

    function _checkFloodCondition(
        string memory location,
        uint256 policyStart,
        uint256 policyEnd
    ) internal view returns (bool) {
        if (policyStart == 0 || policyEnd == 0) return false;

        uint256 currentDay = policyStart / 1 days;
        uint256 endDay = policyEnd / 1 days;

        for (uint256 day = currentDay; day <= endDay; day++) {
            if (dailyRainfall[location][day] >= FLOOD_THRESHOLD) {
                return true;
            }
        }

        return false;
    }

    function getRainfallSum(
        string memory location,
        uint256 daysCount
    ) external view returns (uint256 totalRainfall) {
        if (daysCount == 0) return 0;
        uint256 today = block.timestamp / 1 days;
        // Clamp if not enough history yet; start from day 0
        if (today + 1 < daysCount) {
            for (uint256 d = 0; d <= today; d++) {
                totalRainfall += dailyRainfall[location][d];
            }
            return totalRainfall;
        }
        uint256 startDay = today - daysCount + 1; // safe after clamp
        for (uint256 i = 0; i < daysCount; i++) {
            totalRainfall += dailyRainfall[location][startDay + i];
        }
        return totalRainfall;
    }

    function checkConsecutiveDays(
        string memory location,
        int256 threshold,
        bool above,
        uint256 requiredDays
    ) external view returns (bool met) {
        if (requiredDays == 0) return true;
        WeatherReading[] storage readings = locationWeatherData[location];
        if (readings.length == 0) return false;
        uint256 consecutive = 0;
        uint256 lastDay = 0;
        for (uint256 i = 0; i < readings.length; i++) {
            WeatherReading storage r = readings[i];
            uint256 d = r.timestamp / 1 days;
            // Skip duplicate same-day readings (only first qualifying reading per day counts toward streak)
            bool cond = above ? (r.temperature > threshold) : (r.temperature < threshold);
            if (lastDay == d) {
                // If earlier reading failed but this one passes, count it toward streak (no increment of day index)
                // Do nothing if already counted; streak logic depends on day changes
                continue;
            }
            if (cond) {
                if (lastDay == 0 || d == lastDay + 1) {
                    consecutive++;
                } else {
                    consecutive = 1;
                }
                if (consecutive >= requiredDays) return true;
            } else {
                consecutive = 0;
            }
            lastDay = d;
        }
        return false;
    }
    
    // New accessor for deterministic test instrumentation & off-chain monitoring
    function getWeatherReading(string memory location, uint256 index) external view returns (WeatherReading memory) {
        require(index < locationWeatherData[location].length, "Index out of bounds");
        return locationWeatherData[location][index];
    }

    function processTriggeredClaims(uint256[] memory policyIds)
        external
        onlyRole(TRIGGER_PROCESSOR_ROLE)
        nonReentrant
    {
        for (uint256 i = 0; i < policyIds.length; i++) {
            uint256 policyId = policyIds[i];

            (bool isActive, string memory location) = _getPolicyInfo(policyId);
            if (!isActive) continue;

            (bool triggered, string memory conditionType, uint256 payoutPercentage) =
                this.checkTriggerConditions(location, policyId);

            if (triggered) {
                bytes32 weatherDataHash = _generateWeatherDataHash(location);

                bool success = insurancePool.processClaim(
                    policyId,
                    conditionType,
                    payoutPercentage,
                    weatherDataHash
                );

                if (success) {
                    emit TriggerConditionMet(
                        location,
                        conditionType,
                        block.timestamp,
                        payoutPercentage
                    );
                }
            }
        }
    }

    function _generateWeatherDataHash(string memory location) internal view returns (bytes32) {
        WeatherReading[] storage readings = locationWeatherData[location];
        if (readings.length == 0) return bytes32(0);

        WeatherReading storage latestReading = readings[readings.length - 1];
        return latestReading.dataHash;
    }

    function _getPolicyDates(uint256 policyId) internal view returns (uint256 start, uint256 end) {
        // This would call the insurance pool to get policy dates
        // For now, return 0,0 - this should be implemented based on the insurance pool interface
        return (0, 0);
    }

    function _getPolicyInfo(uint256 policyId) internal view returns (bool isActive, string memory location) {
        // This would call the insurance pool to get policy info
        // For now, return false, "" - this should be implemented based on the insurance pool interface
        return (false, "");
    }

    function _initializeDefaultTriggerConditions() internal {
        // Initialize drought condition
        triggerConditions["drought"].push(TriggerCondition({
            conditionType: "drought",
            threshold: DROUGHT_THRESHOLD,
            duration: DROUGHT_PERIOD,
            requiresConsecutive: false,
            payoutPercentage: 8000
        }));

        // Initialize extreme heat condition
        triggerConditions["extreme_heat"].push(TriggerCondition({
            conditionType: "extreme_heat",
            threshold: uint256(int256(HEAT_THRESHOLD)),
            duration: HEAT_CONSECUTIVE_DAYS * 1 days,
            requiresConsecutive: true,
            payoutPercentage: 6000
        }));

        // Initialize flood condition
        triggerConditions["flood"].push(TriggerCondition({
            conditionType: "flood",
            threshold: FLOOD_THRESHOLD,
            duration: FLOOD_PERIOD,
            requiresConsecutive: false,
            payoutPercentage: 7000
        }));
    }

    function getWeatherData(
        string memory location,
        uint256 fromTimestamp,
        uint256 toTimestamp
    ) external view returns (WeatherReading[] memory) {
        WeatherReading[] storage allReadings = locationWeatherData[location];

        uint256 count = 0;
        for (uint256 i = 0; i < allReadings.length; i++) {
            if (allReadings[i].timestamp >= fromTimestamp &&
                allReadings[i].timestamp <= toTimestamp) {
                count++;
            }
        }

        WeatherReading[] memory filteredReadings = new WeatherReading[](count);
        uint256 index = 0;

        for (uint256 i = 0; i < allReadings.length; i++) {
            if (allReadings[i].timestamp >= fromTimestamp &&
                allReadings[i].timestamp <= toTimestamp) {
                filteredReadings[index] = allReadings[i];
                index++;
            }
        }

        return filteredReadings;
    }

    function getLatestWeatherReading(string memory location)
        external
        view
        returns (WeatherReading memory)
    {
        WeatherReading[] storage readings = locationWeatherData[location];
        require(readings.length > 0, "No weather data available");
        return readings[readings.length - 1];
    }

    // Diagnostic helper (safe to keep for off-chain monitoring and testing)
    function getReadingCount(string memory location) external view returns (uint256) {
        return locationWeatherData[location].length;
    }

    function setInsurancePool(address _insurancePool)
        external
        onlyRole(DEFAULT_ADMIN_ROLE)
    {
        insurancePool = IInsurancePool(_insurancePool);
    }

    function addTriggerCondition(
        string memory location,
        TriggerCondition memory condition
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        triggerConditions[location].push(condition);
    }

    function updateTriggerCondition(
        string memory location,
        uint256 index,
        TriggerCondition memory condition
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(index < triggerConditions[location].length, "Invalid index");
        triggerConditions[location][index] = condition;
    }
}
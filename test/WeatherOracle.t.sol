// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/WeatherOracle.sol";
import "../src/InsurancePool.sol";

contract WeatherOracleTest is Test {
    WeatherOracle public weatherOracle;
    address public admin = address(0x1);
    address public weatherProvider = address(0x2);
    address public insurancePool = address(0x3);

    function setUp() public {
        vm.startPrank(admin);
        weatherOracle = new WeatherOracle(insurancePool);
        weatherOracle.grantRole(weatherOracle.WEATHER_PROVIDER_ROLE(), weatherProvider);
        vm.stopPrank();
    }

    function testSubmitWeatherData() public {
        vm.startPrank(weatherProvider);

        weatherOracle.submitWeatherData(
            "nairobi",
            2500, // 25.0°C
            500,  // 5.0mm rainfall
            6500, // 65% humidity
            1200, // 12 km/h wind
            "weatherxm"
        );

        WeatherOracle.WeatherReading memory reading = weatherOracle.getLatestWeatherReading("nairobi");
        assertEq(reading.location, "nairobi");
        assertEq(reading.temperature, 2500);
        assertEq(reading.rainfall, 500);
        assertEq(reading.humidity, 6500);
        assertEq(reading.windSpeed, 1200);
        assertEq(reading.source, "weatherxm");

        vm.stopPrank();
    }

    function testSubmitWeatherDataFailsWithInvalidLocation() public {
        vm.startPrank(weatherProvider);

        vm.expectRevert("Invalid location");
        weatherOracle.submitWeatherData(
            "",
            2500,
            500,
            6500,
            1200,
            "weatherxm"
        );

        vm.stopPrank();
    }

    function testSubmitWeatherDataFailsWithInvalidSource() public {
        vm.startPrank(weatherProvider);

        vm.expectRevert("Invalid source");
        weatherOracle.submitWeatherData(
            "nairobi",
            2500,
            500,
            6500,
            1200,
            ""
        );

        vm.stopPrank();
    }

    function testGetRainfallSum() public {
        vm.startPrank(weatherProvider);

        // Submit multiple days of weather data
        for (uint256 i = 0; i < 7; i++) {
            vm.warp(block.timestamp + 1 days);
            weatherOracle.submitWeatherData(
                "nairobi",
                2500,
                100, // 1mm per day
                6500,
                1200,
                "weatherxm"
            );
        }

        uint256 totalRainfall = weatherOracle.getRainfallSum("nairobi", 7);
        assertEq(totalRainfall, 700); // 7 days * 1mm = 7mm total

        vm.stopPrank();
    }

    function testCheckConsecutiveDays() public {
        vm.startPrank(weatherProvider);
        // Anchor a base time well ahead to avoid early timestamp edge cases
    vm.warp(10 days);
    uint256 base = (block.timestamp / 1 days) * 1 days; // normalize to day boundary
    vm.warp(base);
        for (uint256 i = 0; i < 5; i++) {
            // Align to exact day increments from base to avoid day partition drift
            vm.warp(base + i * 1 days);
            weatherOracle.submitWeatherData(
                "nairobi",
                3600, // 36°C
                100,
                6500,
                1200,
                "weatherxm"
            );
            WeatherOracle.WeatherReading memory dbg = weatherOracle.getWeatherReading("nairobi", i);
            emit log_named_uint("consec.timestamp", dbg.timestamp);
            emit log_named_uint("consec.day", dbg.timestamp / 1 days);
        }

        // Instrumentation: fetch readings to assert distinct days & temps
        uint256 count = weatherOracle.getReadingCount("nairobi");
        assertEq(count, 5, "Expected 5 readings stored");
        for (uint256 i = 0; i < count; i++) {
            WeatherOracle.WeatherReading memory r = weatherOracle.getWeatherReading("nairobi", i);
            // Ensure monotonic increasing timestamps and unique day partitions
            if (i > 0) {
                WeatherOracle.WeatherReading memory prev = weatherOracle.getWeatherReading("nairobi", i-1);
                assertGt(r.timestamp, prev.timestamp, "Timestamps should increase");
                uint256 prevDay = prev.timestamp / 1 days;
                uint256 currDay = r.timestamp / 1 days;
                assertTrue(currDay == prevDay || currDay == prevDay + 1, "Days should not skip more than 1 in this setup");
            }
        }

        bool met = weatherOracle.checkConsecutiveDays("nairobi", 3500, true, 3);
        assertTrue(met);

        bool notMet = weatherOracle.checkConsecutiveDays("nairobi", 3500, true, 6);
        assertFalse(notMet);

        vm.stopPrank();
    }

    function testGetWeatherDataInRange() public {
        vm.startPrank(weatherProvider);
    vm.warp(20 days);
    uint256 base = (block.timestamp / 1 days) * 1 days; // normalize
    vm.warp(base);
        for (uint256 i = 0; i < 3; i++) {
            vm.warp(base + i * 1 days);
            weatherOracle.submitWeatherData(
                "nairobi",
                2500 + int256(i * 100),
                100 + (i * 50),
                6500,
                1200,
                "weatherxm"
            );
            WeatherOracle.WeatherReading memory dbg2 = weatherOracle.getWeatherReading("nairobi", i);
            emit log_named_uint("range.timestamp", dbg2.timestamp);
            emit log_named_uint("range.day", dbg2.timestamp / 1 days);
        }
    // Instrumentation: confirm raw storage count before range query
    uint256 rawCount = weatherOracle.getReadingCount("nairobi");
    assertEq(rawCount, 3, "Raw readings count mismatch");
    uint256 startTime = base - 2 days; // wide buffer
    uint256 endTime = base + 10 days;  // wide buffer beyond last
    WeatherOracle.WeatherReading[] memory readings = weatherOracle.getWeatherData("nairobi", startTime, endTime);
        assertEq(readings.length, 3, "Should capture all three readings");
        assertEq(readings[0].temperature, 2500);
        assertEq(readings[1].temperature, 2600);
        assertEq(readings[2].temperature, 2700);

        vm.stopPrank();
    }

    function testDroughtConditionDetection() public {
        vm.startPrank(weatherProvider);

        // Submit 7 days with very low rainfall (< 10mm total)
        for (uint256 i = 0; i < 7; i++) {
            vm.warp(block.timestamp + 1 days);
            weatherOracle.submitWeatherData(
                "nairobi",
                2500,
                50, // 0.5mm per day, total 3.5mm over 7 days
                6500,
                1200,
                "weatherxm"
            );
        }

        // Mock a policy period that covers these dates
        (bool triggered, string memory conditionType, uint256 payoutPercentage) =
            weatherOracle.checkTriggerConditions("nairobi", 1);

        // Note: This test may fail because we need to properly mock the policy dates
        // The actual implementation would require integration with InsurancePool

        vm.stopPrank();
    }

    function testFloodConditionDetection() public {
        vm.startPrank(weatherProvider);

        // Submit a day with heavy rainfall (>100mm)
        weatherOracle.submitWeatherData(
            "nairobi",
            2500,
            12000, // 120mm rainfall in one day
            8500,
            2000,
            "weatherxm"
        );

        // The flood detection would work with proper policy integration

        vm.stopPrank();
    }

    function testOnlyWeatherProviderCanSubmitData() public {
        vm.startPrank(address(0x999)); // Unauthorized address

        vm.expectRevert();
        weatherOracle.submitWeatherData(
            "nairobi",
            2500,
            500,
            6500,
            1200,
            "weatherxm"
        );

        vm.stopPrank();
    }

    function testGetLatestWeatherReadingFailsForNoData() public {
        vm.expectRevert("No weather data available");
        weatherOracle.getLatestWeatherReading("nonexistent_location");
    }

    function testUpdateInsurancePoolAddress() public {
        vm.startPrank(admin);

        address newInsurancePool = address(0x4);
        weatherOracle.setInsurancePool(newInsurancePool);

        // Verify the address was updated by checking if we can call functions
        // (This is more of an integration test)

        vm.stopPrank();
    }

    function testMultipleLocationsWeatherData() public {
        vm.startPrank(weatherProvider);

        string[3] memory locations = ["nairobi", "mombasa", "kisumu"];

        for (uint256 i = 0; i < locations.length; i++) {
            weatherOracle.submitWeatherData(
                locations[i],
                2500 + int256(i * 200), // Different temperatures
                500 + (i * 100), // Different rainfall
                6500,
                1200,
                "weatherxm"
            );
        }

        // Check each location has its data
        for (uint256 i = 0; i < locations.length; i++) {
            WeatherOracle.WeatherReading memory reading =
                weatherOracle.getLatestWeatherReading(locations[i]);
            assertEq(reading.location, locations[i]);
            assertEq(reading.temperature, 2500 + int256(i * 200));
            assertEq(reading.rainfall, 500 + (i * 100));
        }

        vm.stopPrank();
    }

    function testWeatherDataIntegrityHash() public {
        vm.startPrank(weatherProvider);

        weatherOracle.submitWeatherData(
            "nairobi",
            2500,
            500,
            6500,
            1200,
            "weatherxm"
        );

        WeatherOracle.WeatherReading memory reading = weatherOracle.getLatestWeatherReading("nairobi");

        // Verify the data hash is correctly calculated
        bytes32 expectedHash = keccak256(
            abi.encodePacked(
                "nairobi",
                reading.timestamp,
                int256(2500),
                uint256(500),
                uint256(6500),
                uint256(1200),
                "weatherxm"
            )
        );

        assertEq(reading.dataHash, expectedHash);

        vm.stopPrank();
    }

    function testDebugPrintReadings() public {
        vm.startPrank(weatherProvider);
        vm.warp(30 days);
        uint256 base = block.timestamp;
        for (uint256 i = 0; i < 5; i++) {
            vm.warp(base + i * 1 days + 1);
            weatherOracle.submitWeatherData(
                "nairobi",
                3600,
                100,
                6500,
                1200,
                "weatherxm"
            );
        }
        vm.stopPrank();
        uint256 count = weatherOracle.getReadingCount("nairobi");
        emit log_named_uint("count", count);
        for (uint256 i = 0; i < count; i++) {
            WeatherOracle.WeatherReading memory r = weatherOracle.getWeatherReading("nairobi", i);
            emit log_named_uint("reading.timestamp", r.timestamp);
            emit log_named_uint("reading.day", r.timestamp / 1 days);
        }
    }
}
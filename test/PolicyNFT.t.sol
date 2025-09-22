// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/PolicyNFT.sol";

contract PolicyNFTTest is Test {
    PolicyNFT public policyNFT;
    address public admin = address(0x1);
    address public minter = address(0x2);
    address public updater = address(0x3);
    address public farmer1 = address(0x4);
    address public farmer2 = address(0x5);

    string constant BASE_IMAGE_URI = "https://microcrop.io/images";

    function setUp() public {
        vm.startPrank(admin);

        policyNFT = new PolicyNFT(BASE_IMAGE_URI);
        policyNFT.grantRole(policyNFT.MINTER_ROLE(), minter);
        policyNFT.grantRole(policyNFT.UPDATER_ROLE(), updater);

        vm.stopPrank();
    }

    function testMintPolicyNFT() public {
        vm.startPrank(minter);

        uint256 tokenId = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6, // 50k USDC coverage
            5000 * 1e6,  // 5k USDC premium
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        assertEq(tokenId, 1);
        assertEq(policyNFT.ownerOf(tokenId), farmer1);
        assertEq(policyNFT.totalSupply(), 1);

        PolicyNFT.PolicyMetadata memory metadata = policyNFT.getPolicyMetadata(tokenId);
        assertEq(metadata.farmerId, "farmer123");
        assertEq(metadata.location, "nairobi");
        assertEq(metadata.cropType, "maize");
        assertEq(metadata.coverageAmount, 50000 * 1e6);
        assertEq(metadata.premium, 5000 * 1e6);
        assertEq(metadata.status, "active");

        vm.stopPrank();
    }

    function testMintPolicyNFTFailsWithInvalidParameters() public {
        vm.startPrank(minter);

        // Test invalid farmer address
        vm.expectRevert("Invalid farmer address");
        policyNFT.mintPolicyNFT(
            address(0),
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        // Test invalid farmer ID
        vm.expectRevert("Invalid farmer ID");
        policyNFT.mintPolicyNFT(
            farmer1,
            "",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        // Test invalid coverage amount
        vm.expectRevert("Invalid coverage amount");
        policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            0,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        // Test invalid season dates
        vm.expectRevert("Invalid season dates");
        policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp + 120 days,
            block.timestamp,
            ""
        );

        vm.stopPrank();
    }

    function testUpdatePolicyStatus() public {
        vm.startPrank(minter);
        uint256 tokenId = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );
        vm.stopPrank();

        vm.startPrank(updater);

        policyNFT.updatePolicyStatus(tokenId, "claimed");

        PolicyNFT.PolicyMetadata memory metadata = policyNFT.getPolicyMetadata(tokenId);
        assertEq(metadata.status, "claimed");

        vm.stopPrank();
    }

    function testUpdatePolicyStatusFailsWithInvalidStatus() public {
        vm.startPrank(minter);
        uint256 tokenId = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );
        vm.stopPrank();

        vm.startPrank(updater);

        vm.expectRevert("Invalid status");
        policyNFT.updatePolicyStatus(tokenId, "invalid_status");

        vm.stopPrank();
    }

    function testGetFarmerTokens() public {
        vm.startPrank(minter);

        // Mint two tokens for same farmer
        policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "mombasa",
            "rice",
            30000 * 1e6,
            3000 * 1e6,
            block.timestamp,
            block.timestamp + 90 days,
            ""
        );

        uint256[] memory farmerTokens = policyNFT.getFarmerTokens("farmer123");
        assertEq(farmerTokens.length, 2);
        assertEq(farmerTokens[0], 1);
        assertEq(farmerTokens[1], 2);

        vm.stopPrank();
    }

    function testGetLocationTokens() public {
        vm.startPrank(minter);

        // Mint tokens for same location, different farmers
        policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        policyNFT.mintPolicyNFT(
            farmer2,
            "farmer456",
            "+254787654321",
            "nairobi",
            "beans",
            25000 * 1e6,
            2500 * 1e6,
            block.timestamp,
            block.timestamp + 90 days,
            ""
        );

        uint256[] memory locationTokens = policyNFT.getLocationTokens("nairobi");
        assertEq(locationTokens.length, 2);
        assertEq(locationTokens[0], 1);
        assertEq(locationTokens[1], 2);

        vm.stopPrank();
    }

    function testTokensByStatus() public {
        vm.startPrank(minter);

        // Mint multiple tokens
        uint256 tokenId1 = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        uint256 tokenId2 = policyNFT.mintPolicyNFT(
            farmer2,
            "farmer456",
            "+254787654321",
            "mombasa",
            "rice",
            30000 * 1e6,
            3000 * 1e6,
            block.timestamp,
            block.timestamp + 90 days,
            ""
        );

        vm.stopPrank();

        // Update one to claimed status
        vm.startPrank(updater);
        policyNFT.updatePolicyStatus(tokenId1, "claimed");
        vm.stopPrank();

        uint256[] memory activeTokens = policyNFT.tokensByStatus("active");
        uint256[] memory claimedTokens = policyNFT.tokensByStatus("claimed");

        assertEq(activeTokens.length, 1);
        assertEq(activeTokens[0], tokenId2);

        assertEq(claimedTokens.length, 1);
        assertEq(claimedTokens[0], tokenId1);
    }

    function testBatchUpdateStatus() public {
        vm.startPrank(minter);

        // Mint multiple tokens
        uint256[] memory tokenIds = new uint256[](3);
        for (uint256 i = 0; i < 3; i++) {
            tokenIds[i] = policyNFT.mintPolicyNFT(
                farmer1,
                string(abi.encodePacked("farmer", vm.toString(i))),
                "+254712345678",
                "nairobi",
                "maize",
                50000 * 1e6,
                5000 * 1e6,
                block.timestamp,
                block.timestamp + 120 days,
                ""
            );
        }

        vm.stopPrank();

        vm.startPrank(updater);

        policyNFT.batchUpdateStatus(tokenIds, "expired");

        for (uint256 i = 0; i < tokenIds.length; i++) {
            PolicyNFT.PolicyMetadata memory metadata = policyNFT.getPolicyMetadata(tokenIds[i]);
            assertEq(metadata.status, "expired");
        }

        vm.stopPrank();
    }

    function testGetActiveTokensForFarmer() public {
        vm.startPrank(minter);

        // Mint multiple tokens for farmer
        uint256 tokenId1 = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        uint256 tokenId2 = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "mombasa",
            "rice",
            30000 * 1e6,
            3000 * 1e6,
            block.timestamp,
            block.timestamp + 90 days,
            ""
        );

        vm.stopPrank();

        // Update one to claimed
        vm.startPrank(updater);
        policyNFT.updatePolicyStatus(tokenId1, "claimed");
        vm.stopPrank();

        uint256[] memory activeTokens = policyNFT.getActiveTokensForFarmer("farmer123");
        assertEq(activeTokens.length, 1);
        assertEq(activeTokens[0], tokenId2);
    }

    function testGetTokensByDateRange() public {
        vm.startPrank(minter);

        uint256 startTime = block.timestamp;

        // Mint tokens with different date ranges
        policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            startTime,
            startTime + 120 days,
            ""
        );

        policyNFT.mintPolicyNFT(
            farmer2,
            "farmer456",
            "+254787654321",
            "mombasa",
            "rice",
            30000 * 1e6,
            3000 * 1e6,
            startTime + 200 days,
            startTime + 300 days,
            ""
        );

        vm.stopPrank();

        uint256[] memory tokensInRange = policyNFT.getTokensByDateRange(
            // Guard against underflow if startTime < 1 days in the test environment
            startTime > 1 days ? startTime - 1 days : 0,
            startTime + 150 days
        );

        assertEq(tokensInRange.length, 1);
        assertEq(tokensInRange[0], 1);
    }

    function testTokenURI() public {
        vm.startPrank(minter);

        uint256 tokenId = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        string memory tokenURI = policyNFT.tokenURI(tokenId);

        // Check that the token URI is a valid base64 encoded JSON
        assertTrue(bytes(tokenURI).length > 0);

        // Should contain the data URL prefix
        bytes memory prefix = bytes("data:application/json;base64,");
        bytes memory uri = bytes(tokenURI);

        bool hasPrefix = true;
        for (uint256 i = 0; i < prefix.length && i < uri.length; i++) {
            if (prefix[i] != uri[i]) {
                hasPrefix = false;
                break;
            }
        }
        assertTrue(hasPrefix);

        vm.stopPrank();
    }

    function testSetBaseImageURI() public {
        vm.startPrank(admin);

        string memory newBaseURI = "https://newdomain.com/images";
        policyNFT.setBaseImageURI(newBaseURI);

        vm.stopPrank();

        vm.startPrank(minter);

        uint256 tokenId = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        PolicyNFT.PolicyMetadata memory metadata = policyNFT.getPolicyMetadata(tokenId);
        assertTrue(bytes(metadata.imageURI).length > 0);

        vm.stopPrank();
    }

    function testPauseUnpause() public {
        vm.startPrank(minter);

        uint256 tokenId = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        vm.stopPrank();

        vm.startPrank(admin);
        policyNFT.pause();
        vm.stopPrank();

        // Transfers should fail when paused
        vm.startPrank(farmer1);
    vm.expectRevert(); // EnforcedPause() custom error
        policyNFT.transferFrom(farmer1, farmer2, tokenId);
        vm.stopPrank();

        vm.startPrank(admin);
        policyNFT.unpause();
        vm.stopPrank();

        // Transfers should work after unpause
        vm.startPrank(farmer1);
        policyNFT.transferFrom(farmer1, farmer2, tokenId);
        assertEq(policyNFT.ownerOf(tokenId), farmer2);
        vm.stopPrank();
    }

    function testOnlyMinterCanMint() public {
        vm.startPrank(address(0x999)); // Unauthorized address

        vm.expectRevert();
        policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );

        vm.stopPrank();
    }

    function testOnlyUpdaterCanUpdateStatus() public {
        vm.startPrank(minter);
        uint256 tokenId = policyNFT.mintPolicyNFT(
            farmer1,
            "farmer123",
            "+254712345678",
            "nairobi",
            "maize",
            50000 * 1e6,
            5000 * 1e6,
            block.timestamp,
            block.timestamp + 120 days,
            ""
        );
        vm.stopPrank();

        vm.startPrank(address(0x999)); // Unauthorized address

        vm.expectRevert();
        policyNFT.updatePolicyStatus(tokenId, "claimed");

        vm.stopPrank();
    }

    function testSupportsInterface() public {
        // Test ERC721 interface
        assertTrue(policyNFT.supportsInterface(type(IERC721).interfaceId));

        // Test AccessControl interface
        assertTrue(policyNFT.supportsInterface(type(IAccessControl).interfaceId));

        // Test ERC721URIStorage interface (if available)
        assertTrue(policyNFT.supportsInterface(0x49064906)); // ERC721URIStorage interface ID
    }
}
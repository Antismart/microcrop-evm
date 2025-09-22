// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/utils/Strings.sol";
import "@openzeppelin/contracts/utils/Base64.sol";

contract PolicyNFT is ERC721, ERC721URIStorage, AccessControl, Pausable {
    using Strings for uint256;

    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");
    bytes32 public constant UPDATER_ROLE = keccak256("UPDATER_ROLE");

    struct PolicyMetadata {
        string farmerId;
        string location;
        string cropType;
        uint256 coverageAmount;
        uint256 seasonStart;
        uint256 seasonEnd;
        string status;
        string imageURI;
        uint256 premium;
        string farmerPhone;
    }

    uint256 private _nextTokenId = 1;
    mapping(uint256 => PolicyMetadata) public policyMetadata;
    mapping(string => uint256[]) public farmerTokens;
    mapping(string => uint256[]) public locationTokens;

    string public baseImageURI;

    event PolicyNFTMinted(
        uint256 indexed tokenId,
        address indexed farmer,
        string farmerId,
        string location,
        string cropType,
        uint256 coverageAmount
    );

    event PolicyStatusUpdated(
        uint256 indexed tokenId,
        string oldStatus,
        string newStatus
    );

    constructor(string memory _baseImageURI) ERC721("Microcrop Policy NFT", "mcPolicy") {
        baseImageURI = _baseImageURI;
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(MINTER_ROLE, msg.sender);
        _grantRole(UPDATER_ROLE, msg.sender);
    }

    function mintPolicyNFT(
        address farmer,
        string memory farmerId,
        string memory farmerPhone,
        string memory location,
        string memory cropType,
        uint256 coverageAmount,
        uint256 premium,
        uint256 seasonStart,
        uint256 seasonEnd,
        string memory imageURI
    ) external onlyRole(MINTER_ROLE) returns (uint256) {
        require(farmer != address(0), "Invalid farmer address");
        require(bytes(farmerId).length > 0, "Invalid farmer ID");
        require(bytes(location).length > 0, "Invalid location");
        require(bytes(cropType).length > 0, "Invalid crop type");
        require(coverageAmount > 0, "Invalid coverage amount");
        require(seasonStart < seasonEnd, "Invalid season dates");

        uint256 newTokenId = _nextTokenId++;

        PolicyMetadata storage metadata = policyMetadata[newTokenId];
        metadata.farmerId = farmerId;
        metadata.location = location;
        metadata.cropType = cropType;
        metadata.coverageAmount = coverageAmount;
        metadata.seasonStart = seasonStart;
        metadata.seasonEnd = seasonEnd;
        metadata.status = "active";
        metadata.imageURI = bytes(imageURI).length > 0 ? imageURI : _generateDefaultImageURI(cropType, location);
        metadata.premium = premium;
        metadata.farmerPhone = farmerPhone;

        farmerTokens[farmerId].push(newTokenId);
        locationTokens[location].push(newTokenId);

        _safeMint(farmer, newTokenId);
        _setTokenURI(newTokenId, _generateTokenURI(newTokenId));

        emit PolicyNFTMinted(newTokenId, farmer, farmerId, location, cropType, coverageAmount);

        return newTokenId;
    }

    function updatePolicyStatus(uint256 tokenId, string memory newStatus)
        external
        onlyRole(UPDATER_ROLE)
    {
        require(_ownerOf(tokenId) != address(0), "Token does not exist");
        require(
            keccak256(bytes(newStatus)) == keccak256(bytes("active")) ||
            keccak256(bytes(newStatus)) == keccak256(bytes("claimed")) ||
            keccak256(bytes(newStatus)) == keccak256(bytes("expired")),
            "Invalid status"
        );

        PolicyMetadata storage metadata = policyMetadata[tokenId];
        string memory oldStatus = metadata.status;
        metadata.status = newStatus;

        _setTokenURI(tokenId, _generateTokenURI(tokenId));

        emit PolicyStatusUpdated(tokenId, oldStatus, newStatus);
    }

    function _generateTokenURI(uint256 tokenId) internal view returns (string memory) {
        PolicyMetadata storage metadata = policyMetadata[tokenId];

        bytes memory json = abi.encodePacked(
            '{"name": "Microcrop Policy #',
            tokenId.toString(),
            '",',
            '"description": "Parametric crop insurance policy for ',
            metadata.cropType,
            ' farming in ',
            metadata.location,
            '",',
            '"image": "',
            metadata.imageURI,
            '",',
            '"attributes": [',
            '{"trait_type": "Farmer ID", "value": "',
            metadata.farmerId,
            '"},',
            '{"trait_type": "Location", "value": "',
            metadata.location,
            '"},',
            '{"trait_type": "Crop Type", "value": "',
            metadata.cropType,
            '"},',
            '{"trait_type": "Coverage Amount (USDC)", "value": ',
            (metadata.coverageAmount / 1e6).toString(),
            '},',
            '{"trait_type": "Premium (USDC)", "value": ',
            (metadata.premium / 1e6).toString(),
            '},',
            '{"trait_type": "Season Start", "value": ',
            metadata.seasonStart.toString(),
            '},',
            '{"trait_type": "Season End", "value": ',
            metadata.seasonEnd.toString(),
            '},',
            '{"trait_type": "Status", "value": "',
            metadata.status,
            '"}',
            ']}'
        );

        return string(
            abi.encodePacked(
                "data:application/json;base64,",
                Base64.encode(json)
            )
        );
    }

    function _generateDefaultImageURI(string memory cropType, string memory location)
        internal
        view
        returns (string memory)
    {
        return string(
            abi.encodePacked(
                baseImageURI,
                "/",
                cropType,
                "-",
                location,
                ".svg"
            )
        );
    }

    function getFarmerTokens(string memory farmerId) external view returns (uint256[] memory) {
        return farmerTokens[farmerId];
    }

    function getLocationTokens(string memory location) external view returns (uint256[] memory) {
        return locationTokens[location];
    }

    function getPolicyMetadata(uint256 tokenId) external view returns (PolicyMetadata memory) {
        require(_ownerOf(tokenId) != address(0), "Token does not exist");
        return policyMetadata[tokenId];
    }

    function totalSupply() external view returns (uint256) {
        return _nextTokenId - 1;
    }

    function tokensByStatus(string memory status) external view returns (uint256[] memory) {
        uint256 totalTokens = _nextTokenId - 1;
        uint256 count = 0;

        for (uint256 i = 1; i <= totalTokens; i++) {
            if (keccak256(bytes(policyMetadata[i].status)) == keccak256(bytes(status))) {
                count++;
            }
        }

        uint256[] memory tokens = new uint256[](count);
        uint256 index = 0;

        for (uint256 i = 1; i <= totalTokens; i++) {
            if (keccak256(bytes(policyMetadata[i].status)) == keccak256(bytes(status))) {
                tokens[index] = i;
                index++;
            }
        }

        return tokens;
    }

    function batchUpdateStatus(uint256[] calldata tokenIds, string memory newStatus)
        external
        onlyRole(UPDATER_ROLE)
    {
        require(
            keccak256(bytes(newStatus)) == keccak256(bytes("active")) ||
            keccak256(bytes(newStatus)) == keccak256(bytes("claimed")) ||
            keccak256(bytes(newStatus)) == keccak256(bytes("expired")),
            "Invalid status"
        );

        for (uint256 i = 0; i < tokenIds.length; i++) {
            uint256 tokenId = tokenIds[i];
            require(_ownerOf(tokenId) != address(0), "Token does not exist");

            PolicyMetadata storage metadata = policyMetadata[tokenId];
            string memory oldStatus = metadata.status;
            metadata.status = newStatus;

            _setTokenURI(tokenId, _generateTokenURI(tokenId));

            emit PolicyStatusUpdated(tokenId, oldStatus, newStatus);
        }
    }

    function setBaseImageURI(string memory _baseImageURI) external onlyRole(DEFAULT_ADMIN_ROLE) {
        baseImageURI = _baseImageURI;
    }

    function pause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }

    function safeMint(address to, uint256 tokenId) public onlyRole(MINTER_ROLE) {
        _safeMint(to, tokenId);
    }

    function _update(address to, uint256 tokenId, address auth)
        internal
        whenNotPaused
        override
        returns (address)
    {
        return super._update(to, tokenId, auth);
    }

    function tokenURI(uint256 tokenId)
        public
        view
        override(ERC721, ERC721URIStorage)
        returns (string memory)
    {
        return super.tokenURI(tokenId);
    }

    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC721, ERC721URIStorage, AccessControl)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    function getActiveTokensForFarmer(string memory farmerId) external view returns (uint256[] memory) {
        uint256[] storage allTokens = farmerTokens[farmerId];
        uint256 activeCount = 0;

        for (uint256 i = 0; i < allTokens.length; i++) {
            if (keccak256(bytes(policyMetadata[allTokens[i]].status)) == keccak256(bytes("active"))) {
                activeCount++;
            }
        }

        uint256[] memory activeTokens = new uint256[](activeCount);
        uint256 index = 0;

        for (uint256 i = 0; i < allTokens.length; i++) {
            if (keccak256(bytes(policyMetadata[allTokens[i]].status)) == keccak256(bytes("active"))) {
                activeTokens[index] = allTokens[i];
                index++;
            }
        }

        return activeTokens;
    }

    function getTokensByDateRange(uint256 startDate, uint256 endDate)
        external
        view
        returns (uint256[] memory) {
        require(startDate <= endDate, "Invalid date range");
        uint256 totalTokens = _nextTokenId - 1;
        uint256 count = 0;

        for (uint256 i = 1; i <= totalTokens; i++) {
            PolicyMetadata storage metadata = policyMetadata[i];
            if (metadata.seasonStart >= startDate && metadata.seasonEnd <= endDate) {
                count++;
            }
        }

        uint256[] memory tokens = new uint256[](count);
        uint256 index = 0;

        for (uint256 i = 1; i <= totalTokens; i++) {
            PolicyMetadata storage metadata = policyMetadata[i];
            if (metadata.seasonStart >= startDate && metadata.seasonEnd <= endDate) {
                tokens[index] = i;
                index++;
            }
        }

        return tokens;
    }
}
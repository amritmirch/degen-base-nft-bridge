// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721URIStorage, ERC721} from "openzeppelin-contracts/contracts/token/ERC721/extensions/ERC721URIStorage.sol";

/// @notice Minimal open-mint collection used to demo the bridge on testnet.
contract DemoNFT is ERC721URIStorage {
    uint256 public nextTokenId;

    constructor() ERC721("Degen Demo NFT", "DDEMO") {}

    function mint(string calldata uri) external returns (uint256 tokenId) {
        tokenId = nextTokenId++;
        _safeMint(msg.sender, tokenId);
        _setTokenURI(tokenId, uri);
    }
}

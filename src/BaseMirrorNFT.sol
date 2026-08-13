// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721URIStorage, ERC721} from "openzeppelin-contracts/contracts/token/ERC721/extensions/ERC721URIStorage.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";

/// @title BaseMirrorNFT
/// @notice Single collection on Base holding every NFT bridged from Degen
///         Chain. Each token carries the exact tokenURI of the original and a
///         pointer back to its origin (collection, tokenId). Only the relayer
///         (contract owner) can mint, and each origin NFT can be minted once.
contract BaseMirrorNFT is ERC721URIStorage, Ownable {
    struct Origin {
        address collection;
        uint256 tokenId;
    }

    uint256 public nextTokenId;
    mapping(uint256 => Origin) public originOf; // mirror tokenId => origin
    mapping(bytes32 => uint256) private _mirrorIdPlusOne; // origin key => mirror id + 1

    event Mirrored(
        uint256 indexed mirrorTokenId,
        address indexed originCollection,
        uint256 indexed originTokenId,
        address to,
        string tokenURI
    );

    constructor(address relayer) ERC721("Degen Bridged NFTs", "DGNB") Ownable(relayer) {}

    function mint(
        address to,
        address originCollection,
        uint256 originTokenId,
        string calldata uri
    ) external onlyOwner returns (uint256 tokenId) {
        bytes32 key = originKey(originCollection, originTokenId);
        require(_mirrorIdPlusOne[key] == 0, "origin already mirrored");

        tokenId = nextTokenId++;
        _mirrorIdPlusOne[key] = tokenId + 1;
        originOf[tokenId] = Origin(originCollection, originTokenId);

        _safeMint(to, tokenId);
        _setTokenURI(tokenId, uri);
        emit Mirrored(tokenId, originCollection, originTokenId, to, uri);
    }

    function originKey(address collection, uint256 tokenId) public pure returns (bytes32) {
        return keccak256(abi.encodePacked(collection, tokenId));
    }

    function isMirrored(address originCollection, uint256 originTokenId) external view returns (bool) {
        return _mirrorIdPlusOne[originKey(originCollection, originTokenId)] != 0;
    }

    function mirrorTokenId(address originCollection, uint256 originTokenId) external view returns (uint256) {
        uint256 idPlusOne = _mirrorIdPlusOne[originKey(originCollection, originTokenId)];
        require(idPlusOne != 0, "not mirrored");
        return idPlusOne - 1;
    }
}

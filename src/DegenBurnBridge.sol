// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC721} from "openzeppelin-contracts/contracts/token/ERC721/IERC721.sol";
import {IERC721Metadata} from "openzeppelin-contracts/contracts/token/ERC721/extensions/IERC721Metadata.sol";
import {IERC721Receiver} from "openzeppelin-contracts/contracts/token/ERC721/IERC721Receiver.sol";

/// @title DegenBurnBridge
/// @notice One-way exit for NFTs leaving Degen Chain. An NFT sent here is
///         locked forever ("burned"); the burn is recorded in an array that
///         the off-chain relayer reads to mint a mirror NFT on Base.
contract DegenBurnBridge is IERC721Receiver {
    struct BurnRecord {
        address collection;
        uint256 tokenId;
        address holder; // receives the mirror NFT on Base
        string tokenURI; // captured at burn time so metadata survives verbatim
        uint64 timestamp;
    }

    BurnRecord[] private _burns;

    event NFTBurned(
        uint256 indexed burnIndex,
        address indexed collection,
        uint256 indexed tokenId,
        address holder,
        string tokenURI
    );

    /// @notice Burn an NFT you own. Requires prior approval for this contract.
    function burn(address collection, uint256 tokenId) external {
        IERC721(collection).transferFrom(msg.sender, address(this), tokenId);
        _record(collection, tokenId, msg.sender);
    }

    /// @notice NFTs sent via safeTransferFrom are recorded automatically.
    function onERC721Received(
        address, /* operator */
        address from,
        uint256 tokenId,
        bytes calldata
    ) external override returns (bytes4) {
        // msg.sender is the NFT collection performing the safe transfer
        _record(msg.sender, tokenId, from);
        return IERC721Receiver.onERC721Received.selector;
    }

    function _record(address collection, uint256 tokenId, address holder) internal {
        string memory uri = "";
        // Not all ERC-721s implement tokenURI; tolerate failures.
        try IERC721Metadata(collection).tokenURI(tokenId) returns (string memory u) {
            uri = u;
        } catch {}

        _burns.push(
            BurnRecord({
                collection: collection,
                tokenId: tokenId,
                holder: holder,
                tokenURI: uri,
                timestamp: uint64(block.timestamp)
            })
        );
        emit NFTBurned(_burns.length - 1, collection, tokenId, holder, uri);
    }

    // ---- server-facing read API ----

    function burnCount() external view returns (uint256) {
        return _burns.length;
    }

    function getBurn(uint256 index) external view returns (BurnRecord memory) {
        return _burns[index];
    }

    /// @notice Paginated read so the relayer can catch up in batches.
    function getBurns(uint256 start, uint256 count) external view returns (BurnRecord[] memory page) {
        uint256 end = start + count;
        if (end > _burns.length) end = _burns.length;
        if (start >= end) return new BurnRecord[](0);
        page = new BurnRecord[](end - start);
        for (uint256 i = start; i < end; i++) {
            page[i - start] = _burns[i];
        }
    }
}

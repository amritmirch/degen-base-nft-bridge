// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {DegenBurnBridge} from "../src/DegenBurnBridge.sol";
import {BaseMirrorNFT} from "../src/BaseMirrorNFT.sol";
import {DemoNFT} from "../src/DemoNFT.sol";

contract BridgeTest is Test {
    DegenBurnBridge bridge;
    BaseMirrorNFT mirror;
    DemoNFT nft;

    address relayer = makeAddr("relayer");
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    string constant URI = "ipfs://QmDemo/1.json";

    function setUp() public {
        bridge = new DegenBurnBridge();
        mirror = new BaseMirrorNFT(relayer);
        nft = new DemoNFT();
    }

    // ---- burn side ----

    function test_burnViaApprove_recordsEverything() public {
        vm.startPrank(alice);
        uint256 id = nft.mint(URI);
        nft.approve(address(bridge), id);
        bridge.burn(address(nft), id);
        vm.stopPrank();

        assertEq(nft.ownerOf(id), address(bridge));
        assertEq(bridge.burnCount(), 1);

        DegenBurnBridge.BurnRecord memory r = bridge.getBurn(0);
        assertEq(r.collection, address(nft));
        assertEq(r.tokenId, id);
        assertEq(r.holder, alice);
        assertEq(r.tokenURI, URI);
    }

    function test_burnViaSafeTransfer_recordsHolder() public {
        vm.startPrank(bob);
        uint256 id = nft.mint(URI);
        nft.safeTransferFrom(bob, address(bridge), id);
        vm.stopPrank();

        DegenBurnBridge.BurnRecord memory r = bridge.getBurn(0);
        assertEq(r.holder, bob);
        assertEq(r.collection, address(nft));
        assertEq(r.tokenURI, URI);
    }

    function test_burn_withoutApproval_reverts() public {
        vm.prank(alice);
        uint256 id = nft.mint(URI);
        vm.prank(alice);
        vm.expectRevert();
        bridge.burn(address(nft), id + 1); // nonexistent token
    }

    function test_getBurns_pagination() public {
        vm.startPrank(alice);
        for (uint256 i = 0; i < 5; i++) {
            uint256 id = nft.mint(URI);
            nft.approve(address(bridge), id);
            bridge.burn(address(nft), id);
        }
        vm.stopPrank();

        DegenBurnBridge.BurnRecord[] memory page = bridge.getBurns(3, 10);
        assertEq(page.length, 2);
        assertEq(page[0].tokenId, 3);
        assertEq(page[1].tokenId, 4);
        assertEq(bridge.getBurns(9, 5).length, 0);
    }

    // ---- mirror side ----

    function test_mint_preservesMetadataAndOrigin() public {
        vm.prank(relayer);
        uint256 mid = mirror.mint(alice, address(nft), 7, URI);

        assertEq(mirror.ownerOf(mid), alice);
        assertEq(mirror.tokenURI(mid), URI);
        (address oc, uint256 oid) = mirror.originOf(mid);
        assertEq(oc, address(nft));
        assertEq(oid, 7);
        assertTrue(mirror.isMirrored(address(nft), 7));
        assertEq(mirror.mirrorTokenId(address(nft), 7), mid);
    }

    function test_mint_rejectsDoubleMint() public {
        vm.startPrank(relayer);
        mirror.mint(alice, address(nft), 7, URI);
        vm.expectRevert("origin already mirrored");
        mirror.mint(bob, address(nft), 7, URI);
        vm.stopPrank();
    }

    function test_mint_rejectsNonRelayer() public {
        vm.prank(alice);
        vm.expectRevert();
        mirror.mint(alice, address(nft), 7, URI);
    }

    // ---- full loop simulated in one test ----

    function test_endToEnd_burnThenRelayThenMint() public {
        vm.startPrank(alice);
        uint256 id = nft.mint(URI);
        nft.approve(address(bridge), id);
        bridge.burn(address(nft), id);
        vm.stopPrank();

        // what the off-chain relayer does:
        DegenBurnBridge.BurnRecord memory r = bridge.getBurn(0);
        vm.prank(relayer);
        uint256 mid = mirror.mint(r.holder, r.collection, r.tokenId, r.tokenURI);

        assertEq(mirror.ownerOf(mid), alice);
        assertEq(mirror.tokenURI(mid), URI);
    }
}

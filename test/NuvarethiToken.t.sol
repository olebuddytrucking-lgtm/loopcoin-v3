// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
contract NuvarethiTokenTest is Test {
    NuvarethiToken token;
    function setUp() public {
        token = new NuvarethiToken(1000 ether, address(this));
        token.sealIssuer(address(this));
    }
    function testMintAndTransfer() public {
        assertEq(token.name(), "Nuvarethi");
        assertEq(token.symbol(), "NUVRTH");
        token.mint(address(this), 10 ether);
        token.transfer(address(0xBEEF), 3 ether);
        assertEq(token.balanceOf(address(0xBEEF)), 3 ether);
        assertEq(token.totalSupply(), 10 ether);
    }
    function testCap() public {
        vm.expectRevert(NuvarethiToken.CapExceeded.selector);
        token.mint(address(this), 1001 ether);
    }
    function testUnauthorizedMint() public {
        vm.prank(address(0xBEEF));
        vm.expectRevert();
        token.mint(address(0xBEEF), 1);
    }
    function testFuzzCap(uint256 amount) public {
        amount = bound(amount, 0, token.cap());
        token.mint(address(this), amount);
        assertEq(token.totalSupply(), amount);
    }
}

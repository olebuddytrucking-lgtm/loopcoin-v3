// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {LoopToken} from "../src/LoopToken.sol";
import {LoopLimit} from "../src/LoopLimit.sol";
import {LoopVaultV2} from "../src/LoopVaultV2.sol";
contract LoopLimitTest is Test {
 LoopToken t;LoopLimit l;LoopVaultV2 v;
 address a=address(0xA1);address b=address(0xB2);address c=address(0xC3);address d=address(0xD4);
 function setUp() public {t=new LoopToken(1000 ether,address(this));t.sealIssuer(address(this));l=new LoopLimit(t,a,5 ether,10 ether);v=new LoopVaultV2(t,[a,b,c]);t.mint(address(l),100 ether);t.mint(address(v),500 ether);}
 function pay(uint256 n) internal {vm.prank(a);l.pay(d,n);}
 function testCapsAndBoundary() public {pay(5 ether);pay(5 ether);vm.warp(block.timestamp+1 days-1);vm.expectRevert();pay(1);vm.warp(block.timestamp+1);pay(5 ether);assertEq(t.balanceOf(d),15 ether);}
 function testUnauthorizedAndLocked() public {vm.expectRevert();vm.prank(d);l.pay(d,1);vm.prank(a);l.setLocked(true);vm.expectRevert();pay(1);assertEq(t.balanceOf(address(l)),100 ether);}
 function testFuzzSingleCap(uint256 n) public {n=bound(n,5 ether+1,100 ether);vm.expectRevert();pay(n);}
 function testCompromisedEverydayCannotDrainVault() public {pay(5 ether);pay(5 ether);vm.prank(a);uint256 id=v.proposeWithdrawal(d,500 ether);vm.prank(a);v.approve(id);vm.warp(block.timestamp+2 days);vm.expectRevert();v.execute(id);assertEq(t.balanceOf(address(v)),500 ether);assertEq(t.balanceOf(d),10 ether);}
}

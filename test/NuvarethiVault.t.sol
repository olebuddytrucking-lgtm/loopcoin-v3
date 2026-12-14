// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {NuvarethiVault} from "../src/NuvarethiVault.sol";
contract NuvarethiVaultTest is Test {
 NuvarethiToken t; NuvarethiVault v;
 address owner=address(0xA11CE);address approver=address(0xB0B);address thief=address(0xBAD);
 function setUp() public {t=new NuvarethiToken(1000 ether,address(this));t.sealIssuer(address(this));v=new NuvarethiVault(t,owner,approver);t.mint(address(v),100 ether);}
 function request() internal returns(uint256){vm.prank(owner);return v.request(thief,10 ether);}
 function approve(uint256 id) internal {vm.prank(approver);v.approve(id);}
 function testOwnerAloneCannotSteal() public {uint256 id=request();vm.expectRevert();vm.prank(owner);v.approve(id);vm.warp(block.timestamp+10 days);vm.expectRevert();v.execute(id);}
 function testApproverAloneCannotSteal() public {vm.expectRevert();vm.prank(approver);v.request(thief,10 ether);}
 function testDelayAndReplay() public {uint256 id=request();approve(id);vm.expectRevert();v.execute(id);vm.warp(block.timestamp+2 days);v.execute(id);assertEq(t.balanceOf(thief),10 ether);vm.expectRevert();v.execute(id);}
 function testCancel() public {uint256 id=request();approve(id);vm.prank(approver);v.cancel(id);vm.warp(block.timestamp+2 days);vm.expectRevert();v.execute(id);}
 function testLockInvalidatesPending() public {uint256 id=request();approve(id);vm.prank(approver);v.lock();vm.prank(owner);v.requestUnlock();vm.prank(approver);v.approveUnlock();vm.warp(block.timestamp+2 days);vm.expectRevert();v.execute(id);assertEq(t.balanceOf(address(v)),100 ether);}
 function testOutsiderCannotLockOrApprove() public {uint256 id=request();vm.expectRevert();vm.prank(thief);v.lock();vm.expectRevert();vm.prank(thief);v.approve(id);}
 function testExpiry() public {uint256 id=request();approve(id);vm.warp(block.timestamp+10 days);vm.expectRevert();v.execute(id);}
 function testFuzzNoEarlyWithdrawal(uint256 elapsed) public {elapsed=bound(elapsed,0,2 days-1);uint256 id=request();approve(id);vm.warp(block.timestamp+elapsed);vm.expectRevert();v.execute(id);assertEq(t.balanceOf(address(v)),100 ether);}
}

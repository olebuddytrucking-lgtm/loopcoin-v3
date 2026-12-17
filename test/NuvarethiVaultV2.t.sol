// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {NuvarethiVaultV2} from "../src/NuvarethiVaultV2.sol";
contract NuvarethiVaultV2Test is Test {
 NuvarethiToken t;NuvarethiVaultV2 v;
 address a=address(0xA1);address b=address(0xB2);address c=address(0xC3);address d=address(0xD4);
 function setUp() public {t=new NuvarethiToken(1000 ether,address(this));t.sealIssuer(address(this));v=new NuvarethiVaultV2(t,[a,b,c]);t.mint(address(v),100 ether);}
 function vote(uint256 id,address signer) internal {vm.prank(signer);v.approve(id);}
 function withdrawal() internal returns(uint256){vm.prank(a);return v.proposeWithdrawal(d,10 ether);}
 function testFuzzAllPairs(uint8 pair) public {pair=uint8(bound(pair,0,2));uint256 id=withdrawal();vote(id,pair==2?b:a);vote(id,pair==0?b:c);vm.warp(block.timestamp+2 days);v.execute(id);assertEq(t.balanceOf(d),10 ether);}
 function testOneSignerCannotExecute() public {uint256 id=withdrawal();vote(id,a);vm.warp(block.timestamp+20 days);vm.expectRevert();v.execute(id);}
 function testDuplicateApproval() public {uint256 id=withdrawal();vote(id,a);vm.expectRevert();vm.prank(a);v.approve(id);}
 function testFuzzDelay(uint256 elapsed) public {elapsed=bound(elapsed,0,2 days-1);uint256 id=withdrawal();vote(id,a);vote(id,b);vm.warp(block.timestamp+elapsed);vm.expectRevert();v.execute(id);}
 function testRecoveryWhileLocked() public {uint256 old=withdrawal();vote(old,a);vote(old,b);vm.prank(b);v.lock();vm.prank(b);uint256 id=v.proposeRotation(a,d);vote(id,b);vote(id,c);vm.warp(block.timestamp+14 days-1);vm.expectRevert();v.execute(id);vm.warp(block.timestamp+1);v.execute(id);assertTrue(v.isSigner(d));assertFalse(v.isSigner(a));assertTrue(v.locked());vm.expectRevert();v.execute(old);vm.prank(d);uint256 unlock=v.proposeUnlock();vote(unlock,d);vote(unlock,c);vm.warp(block.timestamp+2 days);v.execute(unlock);assertFalse(v.locked());}
 function testRotationInvalidatesPending() public {vm.prank(b);uint256 id=v.proposeRotation(a,d);vote(id,b);vote(id,c);vm.warp(block.timestamp+12 days);uint256 w=withdrawal();vote(w,a);vote(w,b);vm.warp(block.timestamp+2 days);v.execute(id);vm.expectRevert();v.execute(w);}
 function testCancellation() public {uint256 id=withdrawal();vote(id,a);vote(id,b);vm.prank(c);v.cancel(id);vm.warp(block.timestamp+2 days);vm.expectRevert();v.execute(id);}
 function testInvalidRotation() public {vm.expectRevert();vm.prank(a);v.proposeRotation(b,c);}
 function testNoArbitraryExecution() public {vm.prank(a);(bool ok,)=address(v).call(abi.encodeWithSignature("execute(address,bytes)",address(t),abi.encodeCall(t.transfer,(d,100 ether))));assertFalse(ok);assertEq(t.balanceOf(address(v)),100 ether);}
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {NuvarethiLimit} from "../src/NuvarethiLimit.sol";
import {NuvarethiVaultV3} from "../src/NuvarethiVaultV3.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

contract NuvarethiLimitBoundarySuite is Test {
    NuvarethiToken token;
    NuvarethiLimit limit;
    NuvarethiVaultV3 vault;
    address constant OWNER=address(0xE11);
    address constant A=address(0xA1);
    address constant B=address(0xB2);
    address constant C=address(0xC3);
    address constant D=address(0xD4);
    address constant R1=address(0xA101);
    address constant R2=address(0xB202);
    address constant R3=address(0xC303);
    function setUp() public {
        token=new NuvarethiToken(1000 ether,address(this));
        token.sealIssuer(address(this));
        limit=new NuvarethiLimit(token,OWNER,5 ether,10 ether);
        vault=new NuvarethiVaultV3(token,[A,B,C]);
        token.mint(address(limit),100 ether);
        token.mint(address(vault),100 ether);
    }
    function pay(address to,uint256 amount) internal {
        vm.prank(OWNER);limit.pay(to,amount);
    }
    function rejectPayment(address to,uint256 amount) internal {
        uint256 spent=limit.spent();
        uint256 last=limit.lastPayment();
        uint256 balance=token.balanceOf(address(limit));
        uint256 recipient=token.balanceOf(to);
        uint256 reserve=token.balanceOf(address(vault));
        vm.expectRevert();
        vm.prank(OWNER);limit.pay(to,amount);
        assertEq(limit.spent(),spent);
        assertEq(limit.lastPayment(),last);
        assertEq(token.balanceOf(address(limit)),balance);
        assertEq(token.balanceOf(to),recipient);
        assertEq(token.balanceOf(address(vault)),reserve);
    }
    function test_ExactSinglePaymentCap() public {
        pay(R1,5 ether);
        assertEq(limit.spent(),5 ether);
        assertEq(token.balanceOf(R1),5 ether);
        // Fresh allowance isolates the single-payment check from aggregate cap.
        vm.warp(limit.lastPayment()+1 days);
        rejectPayment(R1,5 ether+1);
    }
    function test_ExactCumulativeCap() public {
        pay(R1,5 ether);pay(R1,5 ether);
        assertEq(limit.spent(),10 ether);
        assertEq(token.balanceOf(R1),10 ether);
        rejectPayment(R1,1);
    }
    function test_InactivityResetBoundary() public {
        uint256 t0=vm.getBlockTimestamp();
        pay(R1,5 ether);
        vm.warp(t0+10 hours);pay(R2,5 ether);
        uint256 t1=limit.lastPayment();
        assertEq(t1,t0+10 hours);
        vm.warp(t0+24 hours);rejectPayment(R3,1);
        vm.warp(t1+1 days-1);rejectPayment(R3,1);
        vm.warp(t1+1 days);pay(R3,5 ether);
        assertEq(limit.spent(),5 ether);
        assertEq(limit.lastPayment(),t1+1 days);
        assertEq(token.balanceOf(R3),5 ether);
        vm.warp(t1+2 days+1);pay(R3,1 ether);
        assertEq(limit.spent(),1 ether);
    }
    function test_MultipleRecipientsAggregateCap() public {
        pay(R1,3 ether);pay(R2,3 ether);pay(R3,4 ether);
        assertEq(limit.spent(),10 ether);
        assertEq(token.balanceOf(R1),3 ether);
        assertEq(token.balanceOf(R2),3 ether);
        assertEq(token.balanceOf(R3),4 ether);
        rejectPayment(R2,1);
    }
    function test_SpendingLockBlocksPayments() public {
        pay(R1,1 ether);
        vm.prank(OWNER);limit.setLocked(true);
        assertTrue(limit.locked());
        rejectPayment(R2,1 ether);
        vm.expectRevert();vm.prank(A);limit.setLocked(false);
        vm.prank(OWNER);limit.setLocked(false);
        pay(R2,1 ether);assertEq(limit.spent(),2 ether);
    }
    function test_BidirectionalLockIsolation() public {
        pay(R1,1 ether);
        uint256 last=limit.lastPayment();
        vm.prank(A);vault.lock();
        assertTrue(vault.locked());assertFalse(limit.locked());
        assertEq(limit.spent(),1 ether);assertEq(limit.lastPayment(),last);
        pay(R2,1 ether);
        vm.prank(OWNER);limit.setLocked(true);
        uint256 epoch=vault.withdrawalEpoch();
        uint256 gen=vault.generation();
        vm.prank(A);uint256 id=vault.proposeRotation(C,D);
        vm.prank(A);vault.approve(id);
        vm.prank(B);vault.approve(id);
        (,,,,,,,uint256 ready,,,,)=vault.operations(id);
        vm.warp(ready);vault.execute(id);
        assertEq(vault.generation(),gen+1);
        assertEq(vault.withdrawalEpoch(),epoch);
        assertTrue(vault.locked());assertTrue(limit.locked());
        assertFalse(vault.isSigner(C));assertTrue(vault.isSigner(D));
        assertEq(limit.spent(),2 ether);
        assertEq(limit.lastPayment(),last);
        assertEq(token.balanceOf(address(vault)),100 ether);
        assertEq(token.balanceOf(address(limit)),98 ether);
    }
    function test_InsufficientBalanceRollsBackResetAndAccounting() public {
        NuvarethiLimit small=new NuvarethiLimit(token,OWNER,5 ether,10 ether);
        token.mint(address(small),2 ether);
        vm.prank(OWNER);small.pay(R1,1 ether);
        uint256 last=small.lastPayment();
        vm.warp(last+1 days);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector,address(small),1 ether,2 ether));
        vm.prank(OWNER);small.pay(R2,2 ether);
        assertEq(small.spent(),1 ether);
        assertEq(small.lastPayment(),last);
        assertEq(token.balanceOf(address(small)),1 ether);
        assertEq(token.balanceOf(R2),0);
        assertEq(token.balanceOf(address(vault)),100 ether);
        vm.prank(OWNER);small.pay(R2,1 ether);
        assertEq(small.spent(),1 ether);
        assertEq(small.lastPayment(),last+1 days);
        assertEq(token.balanceOf(address(small)),0);
    }
}

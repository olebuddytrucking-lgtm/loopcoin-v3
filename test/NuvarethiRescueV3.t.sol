// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {NuvarethiVaultV3} from "../src/NuvarethiVaultV3.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
contract NuvarethiRescueV3Test is Test {
    NuvarethiToken token;
    NuvarethiVaultV3 vault;
    address constant A = address(0xA1);
    address constant B = address(0xB2);
    address constant C = address(0xC3);
    address constant D = address(0xD4);
    address constant R = address(0xBEEF);
    function setUp() public {
        token = new NuvarethiToken(1000 ether,address(this));
        token.sealIssuer(address(this));
        vault = new NuvarethiVaultV3(token,[A,B,C]);
        token.mint(address(vault),100 ether);
    }
    function withdrawal(uint256 amount) internal returns(uint256) {
        vm.prank(A); return vault.proposeWithdrawal(R,amount);
    }
    function rotation() internal returns(uint256) {
        vm.prank(A); return vault.proposeRotation(C,D);
    }
    function pair(uint256 id) internal {
        vm.prank(A); vault.approve(id);
        vm.prank(B); vault.approve(id);
    }
    function ready(uint256 id) internal view returns(uint256 t) {
        (,,,,,,,t,,,,) = vault.operations(id);
    }
    function flags(uint256 id) internal view returns(bool canceled,bool executed) {
        (,,,,,,,,,,canceled,executed) = vault.operations(id);
    }
    function test_HoldoutCannotVetoRotation() public {
        uint256 id = rotation(); pair(id);
        vm.prank(C); vault.voteCancel(id);
        vm.expectRevert(NuvarethiVaultV3.DuplicateVote.selector);
        vm.prank(C); vault.voteCancel(id);
        vm.prank(C); vault.lock();
        vm.warp(ready(id)); vault.execute(id);
        assertFalse(vault.isSigner(C)); assertTrue(vault.isSigner(D));
        assertTrue(vault.locked()); assertEq(vault.generation(),2);
        vm.expectRevert(NuvarethiVaultV3.NotSigner.selector);
        vm.prank(C); vault.proposeUnlock();
        vm.prank(A); uint256 u = vault.proposeUnlock(); pair(u);
        vm.warp(ready(u)); vault.execute(u); assertFalse(vault.locked());
    }
    function test_IndependentCancellationQuorum() public {
        uint256 id = withdrawal(10 ether); pair(id);
        vm.prank(C); vault.voteCancel(id);
        (bool canceled,) = flags(id); assertFalse(canceled);
        vm.prank(B); vault.voteCancel(id);
        (canceled,) = flags(id); assertTrue(canceled);
        vm.warp(ready(id)); vm.expectRevert(NuvarethiVaultV3.Closed.selector); vault.execute(id);
        assertEq(token.balanceOf(address(vault)),100 ether);
    }
    function test_QuorumAnchorsDeadlineDespiteSpam() public {
        uint256 id = withdrawal(10 ether);
        vm.prank(A); vault.approve(id); assertEq(ready(id),0);
        vm.warp(vm.getBlockTimestamp()+6 days);
        vm.prank(B); vault.approve(id);
        uint256 deadline = ready(id);
        assertEq(deadline,vm.getBlockTimestamp()+2 days);
        for(uint256 i;i<10;i++){vm.prank(C);vault.proposeWithdrawal(R,1);}
        vm.prank(C); vault.approve(id); assertEq(ready(id),deadline);
        vm.warp(deadline-1); vm.expectRevert(NuvarethiVaultV3.TooEarly.selector); vault.execute(id);
        vm.warp(deadline); vault.execute(id);
        assertEq(token.balanceOf(R),10 ether);
        vm.expectRevert(NuvarethiVaultV3.Closed.selector); vault.execute(id);
    }
    function test_StaleWithdrawalAndRotation() public {
        uint256 w = withdrawal(10 ether); pair(w);
        uint256 r = rotation(); pair(r);
        uint256 stale = rotation(); pair(stale);
        vm.warp(ready(r)); vault.execute(r);
        vm.expectRevert(NuvarethiVaultV3.Stale.selector); vault.execute(w);
        vm.expectRevert(NuvarethiVaultV3.Stale.selector); vault.execute(stale);
        assertEq(token.balanceOf(R),0);
    }
    function test_ExpiryBeforeAndAfterQuorum() public {
        uint256 id = withdrawal(10 ether);
        vm.warp(vm.getBlockTimestamp()+7 days+1);
        vm.expectRevert(NuvarethiVaultV3.Expired.selector); vm.prank(A); vault.approve(id);
        uint256 r = rotation(); pair(r);
        vm.warp(ready(r)+7 days+1);
        vm.expectRevert(NuvarethiVaultV3.Expired.selector); vault.execute(r);
        uint256 fresh = rotation(); pair(fresh);
        vm.warp(ready(fresh)); vault.execute(fresh);
        assertTrue(vault.isSigner(D));
    }
    function test_TransferRollbackAndRetry() public {
        uint256 id = withdrawal(101 ether); pair(id); vm.warp(ready(id));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector,address(vault),100 ether,101 ether));
        vault.execute(id);
        (bool canceled,bool executed) = flags(id); assertFalse(canceled); assertFalse(executed);
        assertEq(token.balanceOf(address(vault)),100 ether); assertEq(token.balanceOf(R),0);
        token.mint(address(vault),1 ether); vault.execute(id);
        (,executed) = flags(id); assertTrue(executed); assertEq(token.balanceOf(R),101 ether);
    }
    function test_LockInvalidatesWithdrawalAndUnlockRequiresQuorum() public {
        uint256 id = withdrawal(10 ether); pair(id);
        vm.prank(C); vault.lock();
        vm.expectRevert(NuvarethiVaultV3.Stale.selector); vault.execute(id);
        vm.prank(A); uint256 u = vault.proposeUnlock();
        vm.prank(A); vault.approve(u);
        vm.expectRevert(NuvarethiVaultV3.NoQuorum.selector); vault.execute(u);
        vm.prank(B); vault.approve(u);
        vm.expectRevert(NuvarethiVaultV3.TooEarly.selector); vault.execute(u);
        vm.warp(ready(u)); vault.execute(u);
        assertFalse(vault.locked());
        vm.expectRevert(NuvarethiVaultV3.Stale.selector); vault.execute(id);
    }
    function test_UnauthorizedAndSingleSignerCannotEscalate() public {
        vm.expectRevert(NuvarethiVaultV3.NotSigner.selector); vault.proposeRotation(C,D);
        uint256 id = rotation(); vm.prank(A); vault.approve(id);
        vm.expectRevert(NuvarethiVaultV3.NoQuorum.selector); vault.execute(id);
        assertTrue(vault.isSigner(C)); assertFalse(vault.isSigner(D));
        assertEq(vault.generation(),1);
    }
    function test_InvalidSignerSet() public {
        vm.expectRevert(NuvarethiVaultV3.InvalidSignerSet.selector); new NuvarethiVaultV3(token,[A,A,C]);
        vm.expectRevert(NuvarethiVaultV3.InvalidSignerSet.selector); new NuvarethiVaultV3(token,[A,address(0),C]);
    }
    function test_ApprovalAtExactSevenDays() public {
        uint256 id = withdrawal(20 ether);
        vm.warp(vm.getBlockTimestamp()+7 days);
        pair(id);
        uint256 deadline = ready(id);
        assertEq(deadline,vm.getBlockTimestamp()+2 days);
        vm.warp(deadline-1);
        vm.expectRevert(NuvarethiVaultV3.TooEarly.selector); vault.execute(id);
        vm.warp(deadline); vault.execute(id);
        assertEq(token.balanceOf(R),20 ether);
    }
    function test_ApprovalAfterSevenDaysRejected() public {
        uint256 id = withdrawal(20 ether);
        vm.warp(vm.getBlockTimestamp()+7 days+1);
        vm.expectRevert(NuvarethiVaultV3.Expired.selector);
        vm.prank(A); vault.approve(id);
        assertFalse(vault.approved(id,A));
        assertEq(ready(id),0);
    }
    function test_OutsiderCannotExecuteEarly() public {
        uint256 id = withdrawal(15 ether);
        vm.prank(A); vault.approve(id);
        vm.expectRevert(NuvarethiVaultV3.NoQuorum.selector);
        vm.prank(R); vault.execute(id);
        vm.prank(B); vault.approve(id);
        vm.warp(ready(id)-1);
        vm.expectRevert(NuvarethiVaultV3.TooEarly.selector);
        vm.prank(R); vault.execute(id);
        assertEq(token.balanceOf(R),0);
        (,bool executed) = flags(id); assertFalse(executed);
    }
    function test_OutsiderRelaysOnlyAuthorizedOperation() public {
        uint256 id = withdrawal(15 ether); pair(id);
        uint256 r = rotation();
        vm.warp(ready(id));
        vm.prank(R); vault.execute(id);
        assertEq(token.balanceOf(R),15 ether);
        assertEq(token.balanceOf(address(vault)),85 ether);
        assertEq(vault.generation(),1);
        assertTrue(vault.isSigner(C)); assertFalse(vault.isSigner(D));
        (,bool executed) = flags(r); assertFalse(executed);
    }
}

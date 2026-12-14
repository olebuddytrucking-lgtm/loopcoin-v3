// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {NuvarethiVaultV2} from "../src/NuvarethiVaultV2.sol";
import {NuvarethiLimit} from "../src/NuvarethiLimit.sol";

/// Synthetic funds only. A passing characterization test is not a fix.
contract NuvarethiShieldRegressionTest is Test {
    NuvarethiToken internal token;
    NuvarethiVaultV2 internal vault;
    NuvarethiLimit internal spending;
    address internal constant A = address(0xA1);
    address internal constant B = address(0xB2);
    address internal constant C = address(0xC3);
    address internal constant RECIPIENT = address(0xD4);
    address internal constant EVERYDAY = address(0xE5);
    address internal constant REPLACEMENT = address(0xF6);

    function setUp() public {
        token = new NuvarethiToken(1000 ether, address(this));
        token.sealIssuer(address(this));
        vault = new NuvarethiVaultV2(token, [A, B, C]);
        spending = new NuvarethiLimit(token, EVERYDAY, 5 ether, 10 ether);
        token.mint(address(vault), 100 ether);
        token.mint(address(spending), 20 ether);
    }

    function approvePair(uint256 id) internal {
        vm.prank(A);
        vault.approve(id);
        vm.prank(B);
        vault.approve(id);
    }

    function propose(address recipient, uint256 amount) internal returns (uint256) {
        vm.prank(A);
        return vault.proposeWithdrawal(recipient, amount);
    }

    function pay(uint256 amount) internal {
        vm.prank(EVERYDAY);
        spending.pay(RECIPIENT, amount);
    }

    function testExpiryBoundaryAndNoDoubleExecution() public {
        uint256 id = propose(RECIPIENT, 10 ether);
        approvePair(id);
        vm.warp(block.timestamp + vault.WITHDRAWAL_DELAY() + vault.WINDOW());
        vault.execute(id);
        vm.expectRevert();
        vault.execute(id);
        assertEq(token.balanceOf(RECIPIENT), 10 ether);
        assertEq(token.balanceOf(address(vault)), 90 ether);
    }

    function testOutageRequiresFreshQuorumAndDelay() public {
        uint256 old = propose(RECIPIENT, 10 ether);
        approvePair(old);
        vm.warp(block.timestamp + vault.WITHDRAWAL_DELAY() + vault.WINDOW() + 1);
        vm.expectRevert();
        vault.execute(old);
        uint256 fresh = propose(RECIPIENT, 10 ether);
        assertGt(fresh, old);
        vm.expectRevert();
        vault.execute(fresh);
        approvePair(fresh);
        vm.warp(block.timestamp + vault.WITHDRAWAL_DELAY() - 1);
        vm.expectRevert();
        vault.execute(fresh);
        vm.warp(block.timestamp + 1);
        vault.execute(fresh);
        vm.expectRevert();
        vault.execute(old);
        assertEq(token.balanceOf(RECIPIENT), 10 ether);
        assertEq(token.balanceOf(address(vault)), 90 ether);
    }

    function testThirdApprovalCannotRestartTimer() public {
        uint256 id = propose(RECIPIENT, 10 ether);
        approvePair(id);
        (,,,,, uint256 originalReady,,) = vault.operations(id);
        vm.warp(originalReady - 1 days);
        vm.prank(C);
        vault.approve(id);
        (,,,,, uint256 updatedReady,,) = vault.operations(id);
        assertEq(updatedReady, originalReady);
        vm.warp(originalReady - 1);
        vm.expectRevert();
        vault.execute(id);
        vm.warp(originalReady);
        vault.execute(id);
        assertEq(token.balanceOf(RECIPIENT), 10 ether);
        assertEq(token.balanceOf(address(vault)), 90 ether);
        (,,,,,,, bool completed) = vault.operations(id);
        assertTrue(completed);
    }

    function test_RevertWhen_VaultTransferFails() public {
        uint256 id = propose(RECIPIENT, 101 ether);
        approvePair(id);
        vm.warp(block.timestamp + vault.WITHDRAWAL_DELAY());
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(vault), uint256(100 ether), uint256(101 ether)));
        vault.execute(id);
        (,,,,,,, bool closed) = vault.operations(id);
        assertFalse(closed);
        assertEq(token.balanceOf(address(vault)), 100 ether);
        assertEq(token.balanceOf(RECIPIENT), 0);
        token.mint(address(vault), 1 ether);
        vault.execute(id);
        assertEq(token.balanceOf(RECIPIENT), 101 ether);
        assertEq(token.balanceOf(address(vault)), 0);
        (,,,,,,, bool completed) = vault.operations(id);
        assertTrue(completed);
    }

    function testCooldownUsesLastSuccessfulPayment() public {
        pay(5 ether);
        vm.warp(block.timestamp + 12 hours);
        pay(5 ether);
        uint256 last = spending.lastPayment();
        vm.warp(last + 12 hours);
        vm.expectRevert();
        pay(1);
        assertEq(spending.lastPayment(), last);
        assertEq(spending.spent(), 10 ether);
        vm.warp(last + 1 days);
        pay(5 ether);
        assertEq(token.balanceOf(RECIPIENT), 15 ether);
        assertEq(token.balanceOf(address(vault)), 100 ether);
    }

    function test_RevertWhen_RoutinePaymentFails() public {
        NuvarethiLimit empty = new NuvarethiLimit(token, EVERYDAY, 5 ether, 10 ether);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(empty), uint256(0), uint256(1 ether)));
        vm.prank(EVERYDAY);
        empty.pay(RECIPIENT, 1 ether);
        assertEq(empty.spent(), 0);
        assertEq(empty.lastPayment(), 0);
        assertEq(token.balanceOf(RECIPIENT), 0);
        assertEq(token.balanceOf(address(empty)), 0);
    }

    function test_PaymentSucceedsAfterFunding() public {
        NuvarethiLimit limit = new NuvarethiLimit(token, EVERYDAY, 5 ether, 10 ether);
        token.mint(address(limit), 1 ether);
        vm.prank(EVERYDAY);
        limit.pay(RECIPIENT, 1 ether);
        assertEq(limit.spent(), 1 ether);
        assertEq(limit.lastPayment(), block.timestamp);
        assertEq(token.balanceOf(RECIPIENT), 1 ether);
        assertEq(token.balanceOf(address(limit)), 0);
    }

    function testIndependentEverydayOwnerCannotApproveOrCancelVault() public {
        uint256 id = propose(RECIPIENT, 10 ether);
        vm.expectRevert();
        vm.prank(EVERYDAY);
        vault.approve(id);
        vm.expectRevert();
        vm.prank(EVERYDAY);
        vault.cancel(id);
        pay(5 ether);
        approvePair(id);
        vm.prank(C);
        vault.lock();
        vm.warp(block.timestamp + vault.WITHDRAWAL_DELAY());
        vm.expectRevert();
        vault.execute(id);
        assertEq(token.balanceOf(address(vault)), 100 ether);
        assertEq(token.balanceOf(address(spending)), 15 ether);
        assertEq(token.balanceOf(RECIPIENT), 5 ether);
    }

    /// Characterizes the unresolved single-signer denial-of-service risk.
    function testKnownLimitationRepeatedRotationVeto() public {
        vm.prank(A);
        vault.lock();
        for (uint256 i; i < 2; ++i) {
            vm.prank(A);
            uint256 id = vault.proposeRotation(C, REPLACEMENT);
            approvePair(id);
            vm.prank(C);
            vault.cancel(id);
            vm.warp(block.timestamp + vault.ROTATION_DELAY());
            vm.expectRevert();
            vault.execute(id);
        }
        assertTrue(vault.isSigner(C));
        assertFalse(vault.isSigner(REPLACEMENT));
        assertTrue(vault.locked());
        assertEq(token.balanceOf(address(vault)), 100 ether);
    }
}

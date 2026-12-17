// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {IssuanceController} from "../src/IssuanceController.sol";
import {CommunityTreasury} from "../src/CommunityTreasury.sol";

// Proposed Gate 7A: isolated adversarial calls, exact return data, and rollback.
// Test-only deployment; never broadcast or use real-value assets.
contract Gate7AAdversarialIssuanceTest is Test {
    NuvarethiToken internal token;
    IssuanceController internal issuance;
    CommunityTreasury internal treasury;
    address internal constant GOV = address(0xA11CE);
    address internal constant EMERGENCY = address(0xE911);
    address internal constant OUTSIDER = address(0xBAD);
    address internal constant RECIPIENT = address(0xB0B);
    uint256 internal constant CAP = 1000 ether;
    uint256 internal constant LIMIT = 100 ether;
    bytes32 internal constant PURPOSE = keccak256("test-only grant");
    bytes32 internal constant ID = keccak256("candidate");
    bytes32 internal constant USED = keccak256("used");
    bytes32 internal constant GRANT = keccak256("grant");

    function setUp() public {
        token = new NuvarethiToken(CAP, address(this));
        treasury = new CommunityTreasury(token, address(this));
        issuance = new IssuanceController(token, address(treasury), LIMIT, address(this));
        token.sealIssuer(address(issuance));
        issuance.grantRole(issuance.GOVERNANCE_ROLE(), GOV);
        issuance.grantRole(issuance.EMERGENCY_ROLE(), EMERGENCY);
        treasury.grantRole(treasury.GOVERNANCE_ROLE(), GOV);
        treasury.grantRole(treasury.EMERGENCY_ROLE(), EMERGENCY);
    }

    function _roles(address who) internal view returns (bytes32) {
        return keccak256(abi.encode(
            token.hasRole(token.ISSUER_ROLE(), who),
            token.hasRole(token.DEFAULT_ADMIN_ROLE(), who),
            issuance.hasRole(issuance.GOVERNANCE_ROLE(), who),
            issuance.hasRole(issuance.EMERGENCY_ROLE(), who),
            issuance.hasRole(issuance.DEFAULT_ADMIN_ROLE(), who),
            treasury.hasRole(treasury.GOVERNANCE_ROLE(), who),
            treasury.hasRole(treasury.EMERGENCY_ROLE(), who),
            treasury.hasRole(treasury.DEFAULT_ADMIN_ROLE(), who)
        ));
    }

    function _snapshot(bytes32 id, address caller) internal view returns (bytes32) {
        uint256 period = issuance.currentPeriod();
        bytes32 balances = keccak256(abi.encode(
            token.totalSupply(), token.cap(), token.issuerSealed(),
            token.balanceOf(address(treasury)), token.balanceOf(RECIPIENT),
            token.balanceOf(caller), token.balanceOf(address(issuance)),
            token.balanceOf(GOV), token.balanceOf(EMERGENCY),
            token.balanceOf(OUTSIDER), token.balanceOf(address(this))
        ));
        bytes32 accounting = keccak256(abi.encode(
            period, issuance.epochStart(), issuance.mintedInEpoch(period),
            issuance.mintedInEpoch(period == 0 ? 0 : period - 1),
            issuance.annualIssuanceLimit(), issuance.executedIssuances(id),
            issuance.executedIssuances(USED), treasury.executedGrants(id),
            treasury.executedGrants(GRANT), issuance.issuancePaused(),
            treasury.grantsPaused()
        ));
        return keccak256(abi.encode(
            balances, accounting, _roles(caller), _roles(GOV),
            _roles(EMERGENCY), _roles(OUTSIDER), _roles(address(this)),
            _roles(address(issuance)), _roles(address(treasury))
        ));
    }

    function _reject(address caller, address target, bytes memory data, bytes memory expected, bytes32 id)
        internal
    {
        bytes32 beforeState = _snapshot(id, caller);
        vm.prank(caller);
        (bool ok, bytes memory result) = target.call(data);
        assertFalse(ok, "unexpected success");
        assertEq(result, expected, "wrong revert payload");
        assertEq(_snapshot(id, caller), beforeState, "rejected call mutated tracked state");
    }

    function _denied(address caller, bytes32 role) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector, caller, role);
    }

    function _issue(bytes32 id, uint256 amount) internal {
        uint256 supply = token.totalSupply();
        uint256 balance = token.balanceOf(address(treasury));
        uint256 period = issuance.currentPeriod();
        uint256 minted = issuance.mintedInEpoch(period);
        assertFalse(issuance.executedIssuances(id));
        vm.prank(GOV);
        issuance.issueBudget(id, amount);
        assertTrue(issuance.executedIssuances(id));
        assertEq(token.totalSupply(), supply + amount);
        assertEq(token.balanceOf(address(treasury)), balance + amount);
        assertEq(issuance.mintedInEpoch(period), minted + amount);
        assertLe(token.totalSupply(), CAP);
        assertLe(issuance.mintedInEpoch(period), issuance.annualIssuanceLimit());
    }

    function testFuzz_UnauthorizedMintRollback(address caller, uint256 raw) public {
        vm.assume(caller != address(issuance));
        vm.assume(caller != address(vm));
        uint256 amount = bound(raw, 1, LIMIT);
        assertFalse(token.hasRole(token.ISSUER_ROLE(), caller));
        _reject(caller, address(token), abi.encodeCall(token.mint, (RECIPIENT, amount)),
            _denied(caller, token.ISSUER_ROLE()), ID);
    }

    function testFuzz_UnauthorizedIssuanceRollback(address caller, uint256 raw) public {
        vm.assume(caller != GOV && caller != address(vm));
        uint256 amount = bound(raw, 1, LIMIT);
        assertFalse(issuance.hasRole(issuance.GOVERNANCE_ROLE(), caller));
        _reject(caller, address(issuance), abi.encodeCall(issuance.issueBudget, (ID, amount)),
            _denied(caller, issuance.GOVERNANCE_ROLE()), ID);
    }

    function test_CapExceededRollsBackControllerAndId() public {
        vm.prank(GOV);
        issuance.setAnnualIssuanceLimit(CAP);
        _issue(USED, CAP);
        vm.warp(issuance.epochStart() + 365 days);
        assertEq(issuance.mintedInEpoch(1), 0);
        assertFalse(issuance.executedIssuances(ID));
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (ID, 1)),
            abi.encodeWithSelector(NuvarethiToken.CapExceeded.selector), ID);
    }

    function testFuzz_AnnualBudgetExceeded(uint256 raw) public {
        _issue(USED, LIMIT);
        uint256 amount = bound(raw, 1, CAP - LIMIT);
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (ID, amount)), hex"", ID);
    }

    function test_DuplicateIssuanceAcrossEpochs() public {
        _issue(USED, 1 ether);
        vm.warp(issuance.epochStart() + 365 days);
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (USED, 1 ether)), hex"", USED);
        _issue(ID, 1 ether);
        assertEq(issuance.mintedInEpoch(0), 1 ether);
    }

    function test_PausedIssuanceRollback() public {
        vm.prank(EMERGENCY);
        issuance.pauseIssuance();
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (ID, 1 ether)), hex"", ID);
        vm.prank(GOV);
        issuance.unpauseIssuance();
        _issue(ID, 1 ether);
    }

    function test_RevokedGovernanceRollback() public {
        _issue(USED, 1 ether);
        issuance.revokeRole(issuance.GOVERNANCE_ROLE(), GOV);
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (ID, 1 ether)),
            _denied(GOV, issuance.GOVERNANCE_ROLE()), ID);
    }

    function test_InsufficientTreasuryGrantRollbackAndRetry() public {
        _issue(USED, 1 ether);
        _reject(GOV, address(treasury), abi.encodeCall(treasury.releaseGrant, (GRANT, RECIPIENT, 2 ether, PURPOSE)),
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, address(treasury), 1 ether, 2 ether), GRANT);
        _issue(ID, 1 ether);
        vm.prank(GOV);
        treasury.releaseGrant(GRANT, RECIPIENT, 2 ether, PURPOSE);
        assertTrue(treasury.executedGrants(GRANT));
        assertEq(token.balanceOf(RECIPIENT), 2 ether);
        assertEq(token.balanceOf(address(treasury)), 0);
        assertEq(token.totalSupply(), 2 ether);
    }

    function test_DuplicateAndPausedGrantRollback() public {
        _issue(USED, 10 ether);
        vm.prank(GOV);
        treasury.releaseGrant(GRANT, RECIPIENT, 1 ether, PURPOSE);
        _reject(GOV, address(treasury), abi.encodeCall(treasury.releaseGrant, (GRANT, RECIPIENT, 1 ether, PURPOSE)), hex"", GRANT);
        vm.prank(EMERGENCY);
        treasury.pauseGrants();
        _reject(GOV, address(treasury), abi.encodeCall(treasury.releaseGrant, (ID, RECIPIENT, 1 ether, PURPOSE)), hex"", ID);
    }

    function test_ExactAnnualEpochBoundary() public {
        _issue(USED, LIMIT);
        uint256 boundary = issuance.epochStart() + 365 days;
        vm.warp(boundary - 1);
        assertEq(issuance.currentPeriod(), 0);
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (ID, 1)), hex"", ID);
        vm.warp(boundary);
        assertEq(issuance.currentPeriod(), 1);
        assertEq(issuance.mintedInEpoch(1), 0);
        _issue(ID, LIMIT);
        assertEq(issuance.mintedInEpoch(0), LIMIT);
    }

    function test_EmergencyRoleCannotResumeOrRaiseLimit() public {
        vm.prank(EMERGENCY);
        issuance.pauseIssuance();
        vm.prank(EMERGENCY);
        treasury.pauseGrants();
        _reject(EMERGENCY, address(issuance), abi.encodeCall(issuance.unpauseIssuance, ()),
            _denied(EMERGENCY, issuance.GOVERNANCE_ROLE()), ID);
        _reject(EMERGENCY, address(treasury), abi.encodeCall(treasury.unpauseGrants, ()),
            _denied(EMERGENCY, treasury.GOVERNANCE_ROLE()), ID);
        _reject(EMERGENCY, address(issuance), abi.encodeCall(issuance.setAnnualIssuanceLimit, (LIMIT + 1)),
            _denied(EMERGENCY, issuance.GOVERNANCE_ROLE()), ID);
    }

    function test_InvalidAnnualLimitRollback() public {
        _issue(USED, 10 ether);
        _reject(GOV, address(issuance), abi.encodeCall(issuance.setAnnualIssuanceLimit, (CAP + 1)), hex"", ID);
        _reject(GOV, address(issuance), abi.encodeCall(issuance.setAnnualIssuanceLimit, (10 ether - 1)), hex"", ID);
        vm.prank(GOV);
        issuance.setAnnualIssuanceLimit(10 ether);
        assertEq(issuance.annualIssuanceLimit(), 10 ether);
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (ID, 1)), hex"", ID);
    }

    function test_SealedIssuerCannotBeReassigned() public {
        assertTrue(token.issuerSealed());
        assertTrue(token.hasRole(token.ISSUER_ROLE(), address(issuance)));
        _reject(address(this), address(token), abi.encodeCall(token.sealIssuer, (address(treasury))),
            _denied(address(this), token.DEFAULT_ADMIN_ROLE()), ID);
        _reject(address(this), address(token), abi.encodeCall(token.grantRole, (token.ISSUER_ROLE(), OUTSIDER)),
            abi.encodeWithSelector(NuvarethiToken.IssuerSealed.selector), ID);
        _reject(OUTSIDER, address(token), abi.encodeCall(token.grantRole, (token.DEFAULT_ADMIN_ROLE(), OUTSIDER)),
            abi.encodeWithSelector(NuvarethiToken.IssuerSealed.selector), ID);
    }

    function test_CheckedBudgetOverflowRollback() public {
        _issue(USED, 1 ether);
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (ID, type(uint256).max)),
            abi.encodeWithSignature("Panic(uint256)", uint256(0x11)), ID);
    }

    function test_ZeroAmountAndZeroIdRollback() public {
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (ID, 0)), hex"", ID);
        _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (bytes32(0), 1)), hex"", bytes32(0));
        _reject(address(issuance), address(token), abi.encodeCall(token.mint, (address(0), 1)),
            abi.encodeWithSelector(NuvarethiToken.ZeroAddress.selector), ID);
    }

    function testFuzz_MixedValidAndRejectedIssuance(uint256 seed) public {
        uint256 expectedSupply;
        uint256 expectedRecipient;
        for (uint256 step; step < 8; ++step) {
            bytes32 id = keccak256(abi.encode("sequence", seed, step));
            uint256 amount = 1 + uint256(id) % (10 ether);
            _reject(OUTSIDER, address(issuance), abi.encodeCall(issuance.issueBudget, (id, amount)),
                _denied(OUTSIDER, issuance.GOVERNANCE_ROLE()), id);
            _issue(id, amount);
            expectedSupply += amount;
            _reject(GOV, address(issuance), abi.encodeCall(issuance.issueBudget, (id, amount)), hex"", id);
            vm.prank(GOV);
            treasury.releaseGrant(id, RECIPIENT, amount, PURPOSE);
            expectedRecipient += amount;
            // Fund the treasury before replay so duplicate ID is the only failing guard.
            bytes32 funding = keccak256(abi.encode("replay funding", seed, step));
            _issue(funding, 1);
            expectedSupply += 1;
            _reject(GOV, address(treasury), abi.encodeCall(treasury.releaseGrant, (id, RECIPIENT, 1, PURPOSE)), hex"", id);
            assertEq(token.totalSupply(), expectedSupply);
            assertEq(token.balanceOf(RECIPIENT), expectedRecipient);
            assertEq(token.balanceOf(address(treasury)), expectedSupply - expectedRecipient);
        }
    }
}

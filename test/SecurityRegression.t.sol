// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {MembershipRegistry} from "../src/MembershipRegistry.sol";
import {IssuanceController} from "../src/IssuanceController.sol";
import {CommunityTreasury} from "../src/CommunityTreasury.sol";
import {MemberGovernor} from "../src/MemberGovernor.sol";
contract SecurityRegression is Test {
    NuvarethiToken t; MembershipRegistry r; IssuanceController i; CommunityTreasury tr; MemberGovernor g;
    address alice=address(0xA11CE); address bob=address(0xB0B); address outsider=address(0xBAD);
    function setUp() public {
        t=new NuvarethiToken(1000 ether,address(this));
        r=new MembershipRegistry(address(this));r.setRegistrar(address(this),true);
        r.approveMember(alice);r.approveMember(bob);vm.roll(block.number+1);
        tr=new CommunityTreasury(t,address(this));i=new IssuanceController(t,address(tr),100 ether,address(this));
        t.sealIssuer(address(i));i.grantRole(i.GOVERNANCE_ROLE(),address(this));i.grantRole(i.EMERGENCY_ROLE(),address(this));
        tr.grantRole(tr.GOVERNANCE_ROLE(),address(this));tr.grantRole(tr.EMERGENCY_ROLE(),address(this));
        g=new MemberGovernor(r,1 days,2 days,5000,2);
    }
    function testUnauthorizedIssuance() public {
        vm.expectRevert();vm.prank(outsider);i.issueBudget(keccak256("bad"),1 ether);
    }
    function testReplayAndEpochBoundary() public {
        bytes32 id=keccak256("first");i.issueBudget(id,100 ether);
        vm.expectRevert();i.issueBudget(id,1);
        vm.expectRevert();i.issueBudget(keccak256("over"),1);
        vm.warp(i.epochStart()+365 days);
        i.issueBudget(keccak256("second"),100 ether);
        assertEq(t.totalSupply(),200 ether);
        vm.expectRevert();i.issueBudget(id,1);
    }
    function testPauseDoesNotFreezeMembers() public {
        i.issueBudget(keccak256("issue"),10 ether);
        tr.releaseGrant(keccak256("grant"),alice,5 ether,keccak256("work"));
        i.pauseIssuance();tr.pauseGrants();r.revokeMember(alice);
        vm.expectRevert();i.issueBudget(keccak256("paused"),1);
        vm.expectRevert();tr.releaseGrant(keccak256("paused"),bob,1,keccak256("work"));
        vm.prank(alice);t.transfer(bob,5 ether);assertEq(t.balanceOf(bob),5 ether);
    }
    function testGrantReplayAndInsolvency() public {
        i.issueBudget(keccak256("issue"),10 ether);
        bytes32 id=keccak256("grant");
        tr.releaseGrant(id,alice,5 ether,keccak256("work"));
        vm.expectRevert();tr.releaseGrant(id,bob,1,keccak256("work"));
        vm.expectRevert();tr.releaseGrant(keccak256("too much"),bob,6 ether,keccak256("work"));
    }
    function testSnapshotAndDoubleVote() public {
        vm.prank(alice);uint256 id=g.propose(address(i),abi.encodeCall(i.issueBudget,(keccak256("vote"),1 ether)),keccak256("proposal"));
        r.approveMember(outsider);
        vm.expectRevert();vm.prank(outsider);g.castVote(id,true);
        vm.prank(alice);g.castVote(id,true);
        vm.expectRevert();vm.prank(alice);g.castVote(id,true);
        vm.warp(block.timestamp+1 days);
        vm.expectRevert();g.queue(id);
    }
    function testFuzzBudget(uint256 amount) public {
        amount=bound(amount,1,100 ether);
        i.issueBudget(keccak256("fuzz"),amount);
        assertEq(t.totalSupply(),amount);
        assertEq(t.balanceOf(address(tr)),amount);
        assertLe(t.totalSupply(),t.cap());
    }
}

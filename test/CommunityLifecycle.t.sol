// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {MembershipRegistry} from "../src/MembershipRegistry.sol";
import {IssuanceController} from "../src/IssuanceController.sol";
import {CommunityTreasury} from "../src/CommunityTreasury.sol";
import {MemberGovernor} from "../src/MemberGovernor.sol";
import {RewardDistributor} from "../src/RewardDistributor.sol";
import {MigrationClaim} from "../src/MigrationClaim.sol";
contract CommunityLifecycleTest is Test {
    NuvarethiToken t; MembershipRegistry r; IssuanceController i; CommunityTreasury tr; MemberGovernor g; RewardDistributor rewards; MigrationClaim migration;
    address alice=address(0xA11CE); address bob=address(0xB0B);
    function setUp() public {
        t=new NuvarethiToken(1000 ether,address(this));
        r=new MembershipRegistry(address(this)); r.setRegistrar(address(this),true);
        r.approveMember(alice);r.approveMember(bob);vm.roll(block.number+1);
        g=new MemberGovernor(r,1 days,2 days,5000,2);
        tr=new CommunityTreasury(t,address(this));i=new IssuanceController(t,address(tr),100 ether,address(this));
        t.sealIssuer(address(i));i.grantRole(i.GOVERNANCE_ROLE(),address(g));tr.grantRole(tr.GOVERNANCE_ROLE(),address(g));
        rewards=new RewardDistributor(t,r,address(tr),address(g));migration=new MigrationClaim(t,address(tr),address(g));
    }
    function govern(address target,bytes memory data) internal {
        vm.prank(alice);uint256 id=g.propose(target,data,keccak256(data));
        vm.prank(alice);g.castVote(id,true);
        vm.prank(bob);g.castVote(id,true);
        vm.warp(block.timestamp+1 days);g.queue(id);
        vm.expectRevert();g.execute(id);
        vm.warp(block.timestamp+2 days);g.execute(id);
        vm.expectRevert();g.execute(id);
    }
    function testLifecycle() public {
        govern(address(i),abi.encodeCall(i.issueBudget,(keccak256("issue"),100 ether)));
        assertEq(t.totalSupply(),100 ether);
        govern(address(tr),abi.encodeCall(tr.releaseGrant,(keccak256("grant"),alice,10 ether,keccak256("work"))));
        vm.prank(alice);t.transfer(bob,3 ether);assertEq(t.balanceOf(bob),3 ether);
        bytes32 program=keccak256("program");
        govern(address(tr),abi.encodeCall(tr.releaseGrant,(keccak256("fund rewards"),address(rewards),5 ether,program)));
        bytes32 leaf=keccak256(bytes.concat(keccak256(abi.encode(program,alice,5 ether))));
        govern(address(rewards),abi.encodeCall(rewards.createProgram,(program,leaf,5 ether,uint64(block.timestamp+10 days))));
        bytes32[] memory proof=new bytes32[](0);
        vm.prank(alice);rewards.claim(program,5 ether,proof);
        assertEq(t.balanceOf(alice),12 ether);
        govern(address(tr),abi.encodeCall(tr.releaseGrant,(keccak256("fund migration"),address(migration),7 ether,keccak256("migration"))));
        bytes32 root=keccak256(bytes.concat(keccak256(abi.encode(bob,bob,7 ether))));
        govern(address(migration),abi.encodeCall(migration.configure,(root,7 ether,uint64(block.timestamp+10 days))));
        vm.prank(bob);migration.claim(bob,7 ether,proof);
        assertEq(t.balanceOf(bob),10 ether);
        assertEq(t.balanceOf(address(tr))+t.balanceOf(alice)+t.balanceOf(bob),t.totalSupply());
    }
}

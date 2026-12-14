// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {IssuanceController} from "../src/IssuanceController.sol";
import {CommunityTreasury} from "../src/CommunityTreasury.sol";
contract Handler is Test {
 NuvarethiToken public t; IssuanceController public i; CommunityTreasury public tr;
 uint256 public nonce; address public alice=address(0xA11CE); address public bob=address(0xB0B);
 constructor(NuvarethiToken t_,IssuanceController i_,CommunityTreasury tr_){t=t_;i=i_;tr=tr_;}
 function issue(uint256 n) external {uint256 room=i.annualIssuanceLimit()-i.mintedInEpoch(i.currentPeriod()); uint256 capRoom=t.cap()-t.totalSupply(); if(room>capRoom)room=capRoom;if(room==0)return;i.issueBudget(bytes32(++nonce),bound(n,1,room));}
 function grant(uint256 n,bool toAlice) external {uint256 bal=t.balanceOf(address(tr));if(bal==0)return;tr.releaseGrant(bytes32(++nonce),toAlice?alice:bob,bound(n,1,bal),keccak256("test"));}
 function transfer(uint256 n,bool fromAlice) external {address from=fromAlice?alice:bob;uint256 bal=t.balanceOf(from);if(bal==0)return;vm.prank(from);t.transfer(fromAlice?bob:alice,bound(n,1,bal));}
 function rollover(uint8 days_) external {vm.warp(block.timestamp+uint256(days_)*1 days);}
}
contract IssuanceInvariant is StdInvariant,Test {
 NuvarethiToken t;IssuanceController i;CommunityTreasury tr;Handler h;
 function setUp() public {t=new NuvarethiToken(1000 ether,address(this));tr=new CommunityTreasury(t,address(this));i=new IssuanceController(t,address(tr),100 ether,address(this));t.sealIssuer(address(i));h=new Handler(t,i,tr);i.grantRole(i.GOVERNANCE_ROLE(),address(h));tr.grantRole(tr.GOVERNANCE_ROLE(),address(h));bytes4[] memory s=new bytes4[](4);s[0]=h.issue.selector;s[1]=h.grant.selector;s[2]=h.transfer.selector;s[3]=h.rollover.selector;targetSelector(FuzzSelector({addr:address(h),selectors:s}));targetContract(address(h));}
 function invariant_supply() public view {assertLe(t.totalSupply(),t.cap());assertEq(t.totalSupply(),t.balanceOf(address(tr))+t.balanceOf(h.alice())+t.balanceOf(h.bob()));}
 function invariant_budget() public view {assertLe(i.mintedInEpoch(i.currentPeriod()),i.annualIssuanceLimit());}
}

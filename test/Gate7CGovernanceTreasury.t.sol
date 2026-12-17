// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {MemberGovernor as G} from "../src/MemberGovernor.sol";
import {MembershipRegistry as R} from "../src/MembershipRegistry.sol";
import {CommunityTreasury as T} from "../src/CommunityTreasury.sol";
import {RewardDistributor as D} from "../src/RewardDistributor.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";

contract Gate7CGovernanceTreasuryTest is Test {
    G g;
    R r;
    T tr;
    D rewards;
    NuvarethiToken token;
    address constant A=address(0xA11CE);
    address constant B=address(0xB0B);
    address constant C=address(0xCA11);
    address constant E=address(0xE911);
    address constant X=address(0xBAD);
    bytes32 constant PURPOSE=keccak256("test purpose");
    bytes32 constant PROGRAM=keccak256("reward program");

    function setUp() public {
        r=new R(address(this));
        r.setRegistrar(address(this),true);
        r.approveMember(A);r.approveMember(B);r.approveMember(C);
        vm.roll(block.number+1);
        g=new G(r,1 days,2 days,5000,1);
        token=new NuvarethiToken(1000 ether,address(this));
        token.sealIssuer(address(this));
        tr=new T(token,address(this));
        tr.grantRole(tr.GOVERNANCE_ROLE(),address(g));
        tr.grantRole(tr.EMERGENCY_ROLE(),E);
        rewards=new D(token,r,address(tr),address(g));
        token.mint(address(tr),100 ether);
    }
    function grantId(uint256 n) internal pure returns(bytes32){return bytes32(n);}
    function grantData(uint256 n,address recipient,uint256 amount) internal pure returns(bytes memory){
        return abi.encodeCall(T.releaseGrant,(grantId(n),recipient,amount,PURPOSE));
    }
    function propose(address target,bytes memory data) internal returns(uint256 id){
        vm.prank(A);id=g.propose(target,data,keccak256(data));
        G.Proposal memory p=g.proposal(id);
        assertEq(p.snapshot,block.number-1);
        assertEq(p.end,block.timestamp+1 days);
        assertEq(p.target,target);assertEq(p.data,data);
    }
    function grant(uint256 n,address who,uint256 amount) internal returns(uint256){
        return propose(address(tr),grantData(n,who,amount));
    }
    function vote(uint256 id,address who,bool support) internal {
        vm.prank(who);g.castVote(id,support);
    }
    function majority(uint256 id) internal {vote(id,A,true);vote(id,B,true);}
    function queueAtEnd(uint256 id) internal {
        vm.warp(g.proposal(id).end);
        vm.prank(X);g.queue(id);
        assertEq(g.proposal(id).eta,block.timestamp+2 days);
    }
    function executeAtEta(uint256 id) internal {
        vm.warp(g.proposal(id).eta);
        vm.prank(X);g.execute(id);assertTrue(g.proposal(id).executed);
        conserved();
    }
    function conserved() internal view {
        assertEq(token.totalSupply(),100 ether);
        assertEq(token.balanceOf(address(tr))+token.balanceOf(address(rewards))
            +token.balanceOf(A)+token.balanceOf(B)+token.balanceOf(C)+token.balanceOf(E)+token.balanceOf(X),100 ether);
        assertLe(rewards.reserved(),token.balanceOf(address(rewards)));
    }
    function proposalState(uint256 id) internal view returns(bytes32){
        G.Proposal memory p=g.proposal(id);
        return keccak256(abi.encode(p,g.hasVoted(id,A),g.hasVoted(id,B),g.hasVoted(id,C),g.hasVoted(id,X),g.hasVoted(id,E)));
    }
    function membershipState(uint256 id) internal view returns(bytes32 h){
        h=keccak256(abi.encode(r.activeMemberCount(),r.statusOf(A),r.statusOf(B),r.statusOf(C),r.statusOf(X),r.statusOf(E)));
        if(id!=0 && g.proposal(id).target!=address(0)){
            uint48 s=g.proposal(id).snapshot;
            h=keccak256(abi.encode(h,r.activeMemberCountAt(s),r.isActiveMemberAt(A,s),r.isActiveMemberAt(B,s),r.isActiveMemberAt(C,s),r.isActiveMemberAt(X,s),r.isActiveMemberAt(E,s)));
        }
    }
    function treasuryState(uint256 n) internal view returns(bytes32){
        return keccak256(abi.encode(tr.grantsPaused(),tr.executedGrants(grantId(n)),
            token.balanceOf(address(tr)),tr.hasRole(tr.GOVERNANCE_ROLE(),address(g)),
            tr.hasRole(tr.GOVERNANCE_ROLE(),E),tr.hasRole(tr.EMERGENCY_ROLE(),E)));
    }
    function rewardState() internal view returns(bytes32){
        (bytes32 root,uint256 remaining,uint64 expiry,bool closed)=rewards.programs(PROGRAM);
        return keccak256(abi.encode(root,remaining,expiry,closed,rewards.reserved(),token.balanceOf(address(rewards)),rewards.claimed(PROGRAM,A),rewards.claimed(PROGRAM,B)));
    }
    function balanceState() internal view returns(bytes32){
        return keccak256(abi.encode(token.totalSupply(),token.balanceOf(A),token.balanceOf(B),token.balanceOf(C),token.balanceOf(E),token.balanceOf(X)));
    }
    function snapshot(uint256 id,uint256 n) internal view returns(bytes32){
        return keccak256(abi.encode(g.proposalCount(),proposalState(id),membershipState(id),treasuryState(n),rewardState(),balanceState()));
    }
    function reject(address caller,address target,bytes memory data,bytes memory reason,uint256 id,uint256 n) internal {
        bytes32 beforeState=snapshot(id,n);
        vm.prank(caller);(bool ok,bytes memory out)=target.call(data);
        assertFalse(ok,"unexpected success");assertEq(out,reason,"unexpected revert");
        assertEq(snapshot(id,n),beforeState,"rollback drift");conserved();
    }
    function rejectVote(uint256 id,address who,bool support) internal {
        reject(who,address(g),abi.encodeCall(G.castVote,(id,support)),bytes(""),id,1);
    }
    function rejectQueue(uint256 id) internal {
        reject(X,address(g),abi.encodeCall(G.queue,(id)),bytes(""),id,1);
    }
    function rejectExecute(uint256 id,uint256 n) internal {
        // Governor deliberately wraps failed downstream calls in a bare require.
        reject(X,address(g),abi.encodeCall(G.execute,(id)),bytes(""),id,n);
    }
    function test_SnapshotMembershipChangesAndDuplicateVote() public {
        uint256 id=grant(1,A,1 ether);
        r.approveMember(X);r.suspendMember(B);r.revokeMember(C);
        assertEq(r.activeMemberCountAt(g.proposal(id).snapshot),3);
        rejectVote(id,X,true);
        vote(id,B,true);vote(id,C,true);
        rejectVote(id,B,false);
        assertEq(g.proposal(id).yes,2);
        assertEq(g.proposal(id).no,0);
        queueAtEnd(id);executeAtEta(id);
    }
    function test_SameBlockEnrollmentCannotProposeOrVote() public {
        r.approveMember(X);
        bytes memory data=grantData(1,A,1);
        reject(X,address(g),abi.encodeCall(G.propose,(address(tr),data,PURPOSE)),bytes(""),0,1);
        uint256 id=grant(1,A,1);
        rejectVote(id,X,true);
        vm.roll(block.number+1);
        rejectVote(id,X,true);
        vm.prank(X);uint256 next=g.propose(address(tr),data,PURPOSE);
        vote(next,X,true);assertEq(g.proposal(next).yes,1);
    }
    function test_QuorumRoundsUpAndCountsNoVotes() public {
        uint256 id=grant(1,A,1);
        vote(id,A,true);
        vm.warp(g.proposal(id).end);
        rejectQueue(id); // ceil(3 * 50%) = 2, not 1.
        uint256 next=grant(2,B,1);
        vote(next,A,true);vote(next,B,true);vote(next,C,false);
        queueAtEnd(next);executeAtEta(next);
    }
    function test_MinimumQuorumIndependentOfPercentage() public {
        // The alternate governor has a one-vote percentage threshold but a three-vote floor.
        g=new G(r,1 days,2 days,1000,3);
        tr.grantRole(tr.GOVERNANCE_ROLE(),address(g));
        uint256 id=grant(1,A,1);
        majority(id);vm.warp(g.proposal(id).end);rejectQueue(id);
        uint256 next=grant(2,B,1);
        majority(next);vote(next,C,false);queueAtEnd(next);executeAtEta(next);
    }
    function test_TieAndMinorityCannotQueue() public {
        uint256 tied=grant(1,A,1);vote(tied,A,true);vote(tied,B,false);
        uint256 lost=grant(2,B,1);vote(lost,A,true);vote(lost,B,false);vote(lost,C,false);
        vm.warp(g.proposal(tied).end);
        rejectQueue(tied);rejectQueue(lost);
    }
    function test_ExactVotingAndTimelockBoundaries() public {
        uint256 id=grant(1,A,2 ether);
        rejectExecute(id,1);
        vote(id,A,true);
        vm.warp(g.proposal(id).end-1);
        rejectQueue(id);vote(id,B,true);
        vm.warp(g.proposal(id).end);
        rejectVote(id,C,true);
        queueAtEnd(id);rejectQueue(id);
        vm.warp(g.proposal(id).eta-1);rejectExecute(id,1);
        executeAtEta(id);rejectExecute(id,1);
        assertEq(token.balanceOf(A),2 ether);
    }
    function test_QueueAndExecutionExpiryInclusive() public {
        uint256 id=grant(1,A,1);majority(id);
        uint256 late=grant(2,B,1);majority(late);
        vm.warp(uint256(g.proposal(id).end)+30 days);
        vm.prank(X);g.queue(id);
        vm.warp(block.timestamp+1);rejectQueue(late);
        vm.warp(uint256(g.proposal(id).eta)+30 days);
        vm.prank(X);g.execute(id);
        assertTrue(g.proposal(id).executed);conserved();
    }
    function test_ExpiredExecutionCannotReleaseFunds() public {
        uint256 id=grant(1,A,1 ether);majority(id);queueAtEnd(id);
        vm.warp(uint256(g.proposal(id).eta)+30 days+1);
        rejectExecute(id,1);assertFalse(tr.executedGrants(grantId(1)));
    }
    function test_DuplicateGrantAcrossProposalsAndInsolvency() public {
        uint256 first=grant(1,A,60 ether);majority(first);queueAtEnd(first);executeAtEta(first);
        uint256 duplicate=grant(1,B,1);majority(duplicate);queueAtEnd(duplicate);
        vm.warp(g.proposal(duplicate).eta);rejectExecute(duplicate,1);
        uint256 insolvent=grant(2,B,41 ether);majority(insolvent);queueAtEnd(insolvent);
        vm.warp(g.proposal(insolvent).eta);rejectExecute(insolvent,2);
        assertFalse(tr.executedGrants(grantId(2)));
        assertEq(token.balanceOf(address(tr)),40 ether);
    }
    function test_EmergencyCannotDistributeOrResumeAndPausedRetry() public {
        uint256 id=grant(1,A,5 ether);majority(id);queueAtEnd(id);
        vm.prank(E);tr.pauseGrants();
        reject(E,address(tr),grantData(1,E,1),abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector,E,tr.GOVERNANCE_ROLE()),id,1);
        reject(E,address(tr),abi.encodeCall(T.unpauseGrants,()),abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector,E,tr.GOVERNANCE_ROLE()),id,1);
        reject(X,address(tr),grantData(1,X,1),abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector,X,tr.GOVERNANCE_ROLE()),id,1);
        vm.warp(g.proposal(id).eta);rejectExecute(id,1);
        uint256 resume=propose(address(tr),abi.encodeCall(T.unpauseGrants,()));
        majority(resume);queueAtEnd(resume);executeAtEta(resume);
        assertFalse(tr.grantsPaused());
        vm.prank(X);g.execute(id);assertTrue(g.proposal(id).executed);
        assertEq(token.balanceOf(A),5 ether);conserved();
    }
    function test_RegistrarAuthorityAndUnknownProposalRollback() public {
        reject(X,address(r),abi.encodeCall(R.approveMember,(X)),abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector,X,r.REGISTRAR_ROLE()),0,1);
        rejectVote(999,A,true);rejectQueue(999);rejectExecute(999,1);
    }
    function rewardProgram(uint256 amount,uint64 expiry) internal returns(uint256){
        bytes32 leaf=keccak256(bytes.concat(keccak256(abi.encode(PROGRAM,A,amount))));
        return propose(address(rewards),abi.encodeCall(D.createProgram,(PROGRAM,leaf,amount,expiry)));
    }
    function test_RewardReservationClaimAndExpiryAccounting() public {
        uint256 funding=grant(1,address(rewards),10 ether);majority(funding);queueAtEnd(funding);executeAtEta(funding);
        uint64 expiry=uint64(block.timestamp+10 days);
        uint256 program=rewardProgram(4 ether,expiry);majority(program);queueAtEnd(program);executeAtEta(program);
        assertEq(rewards.reserved(),4 ether);
        bytes32[] memory proof=new bytes32[](0);
        reject(B,address(rewards),abi.encodeCall(D.claim,(PROGRAM,4 ether,proof)),bytes(""),program,1);
        r.suspendMember(A);
        reject(A,address(rewards),abi.encodeCall(D.claim,(PROGRAM,4 ether,proof)),bytes(""),program,1);
        r.approveMember(A);
        vm.warp(expiry);
        reject(X,address(rewards),abi.encodeCall(D.closeExpired,(PROGRAM)),bytes(""),program,1);
        vm.prank(A);rewards.claim(PROGRAM,4 ether,proof);
        reject(A,address(rewards),abi.encodeCall(D.claim,(PROGRAM,4 ether,proof)),bytes(""),program,1);
        vm.warp(uint256(expiry)+1);rewards.closeExpired(PROGRAM);
        assertEq(rewards.reserved(),0);assertEq(token.balanceOf(A),4 ether);
        reject(X,address(rewards),abi.encodeCall(D.closeExpired,(PROGRAM)),bytes(""),program,1);conserved();
    }
    function test_ExpiredUnclaimedRewardReturnsToTreasury() public {
        uint256 funding=grant(1,address(rewards),10 ether);majority(funding);queueAtEnd(funding);executeAtEta(funding);
        uint64 expiry=uint64(block.timestamp+10 days);
        uint256 program=rewardProgram(10 ether,expiry);majority(program);queueAtEnd(program);executeAtEta(program);
        vm.warp(uint256(expiry)+1);
        bytes32[] memory proof=new bytes32[](0);
        reject(A,address(rewards),abi.encodeCall(D.claim,(PROGRAM,10 ether,proof)),bytes(""),program,1);
        rewards.closeExpired(PROGRAM);
        assertEq(rewards.reserved(),0);assertEq(token.balanceOf(address(tr)),100 ether);conserved();
    }
    function testFuzz_MixedGovernanceGrantLifecycle(uint256 seed) public {
        uint256 expectedPaid;
        for(uint256 k=1;k<=6;k++){
            uint256 z=uint256(keccak256(abi.encode(seed,k)));
            uint256 amount=1+z%(20 ether);
            uint256 id=grant(k,A,amount);
            vote(id,A,true);
            bool pass=(z>>8)%2==0;
            if(pass)vote(id,B,true);
            else vote(id,B,false);
            vm.warp(g.proposal(id).end);
            if(!pass){rejectQueue(id);continue;}
            vm.prank(X);g.queue(id);
            vm.warp(g.proposal(id).eta);
            if((z>>16)%3==0){
                vm.warp(uint256(g.proposal(id).eta)+30 days+1);
                rejectExecute(id,k);
            }else if(amount>100 ether-expectedPaid){
                rejectExecute(id,k);
            }else{
                vm.prank(X);g.execute(id);expectedPaid+=amount;
                assertTrue(tr.executedGrants(grantId(k)));
                rejectExecute(id,k);
            }
            assertEq(token.balanceOf(A),expectedPaid);
            assertEq(token.balanceOf(address(tr)),100 ether-expectedPaid);
            conserved();
        }
    }
}

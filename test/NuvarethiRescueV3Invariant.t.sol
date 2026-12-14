// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {NuvarethiVaultV3} from "../src/NuvarethiVaultV3.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

contract NuvarethiRescueV3Handler is Test {
    NuvarethiToken public token;
    NuvarethiVaultV3 public vault;
    address[3] public actors = [address(0xA1),address(0xB2),address(0xC3)];
    address constant R = address(0xBEEF);
    uint256 public gen = 1;
    uint256 public epoch;
    bool public locked;
    uint256 public count;
    uint256 public paid;
    uint256 public withdrawals;
    uint256 public rotations;
    uint256 public unlocks;
    uint256 public cancellations;
    uint256 public quorums;
    uint256 public staleRejects;
    uint256 public expiredRejects;
    struct Op {
        uint8 kind; address target; address replacement; uint256 amount;
        uint256 generation; uint256 ep; uint256 created; uint256 ready;
        uint8 votes; uint8 cancels; bool canceled; bool executed;
    }
    mapping(uint256=>Op) internal ops;
    mapping(uint256=>mapping(address=>bool)) internal votes;
    mapping(uint256=>mapping(address=>bool)) internal cancels;
    constructor() {
        token = new NuvarethiToken(2000 ether,address(this));
        vault = new NuvarethiVaultV3(token,actors);
    }
    function initialize() external {
        token.sealIssuer(address(this));
        token.mint(address(vault),1000 ether);
    }
    function _propose(uint8 k,uint256 seed,uint256 amount) internal returns(uint256 id) {
        address a = actors[seed%3];
        address t = k==0?R:k==1?a:address(0);
        address r = k==1?address(uint160(0x10000+count)):address(0);
        vm.prank(a);
        if(k==0) id=vault.proposeWithdrawal(t,amount);
        else if(k==1) id=vault.proposeRotation(t,r);
        else id=vault.proposeUnlock();
        assertEq(id,++count);
        ops[id]=Op(k,t,r,amount,gen,epoch,vm.getBlockTimestamp(),0,0,0,false,false);
    }
    function propose(uint256 seed,uint256 actor,uint256 amount) external {
        uint8 k=uint8(seed%3);
        if((k==0&&locked)||(k==2&&!locked)) return;
        _propose(k,actor,k==0?bound(amount,1 ether,25 ether):0);
    }
    function _error(Op storage o) internal view returns(bytes4) {
        if(o.canceled||o.executed) return NuvarethiVaultV3.Closed.selector;
        if(o.generation!=gen||(o.kind!=1&&o.ep!=epoch)) return NuvarethiVaultV3.Stale.selector;
        if(vm.getBlockTimestamp()>(o.ready==0?o.created+7 days:o.ready+7 days)) return NuvarethiVaultV3.Expired.selector;
        return bytes4(0);
    }
    function _vote(uint256 id,uint256 actor,bool cancel) internal {
        Op storage o=ops[id];
        address a=actors[actor%3];
        bytes4 err=_error(o);
        if(err==0&&(cancel?cancels[id][a]:votes[id][a])) err=NuvarethiVaultV3.DuplicateVote.selector;
        if(err!=0) vm.expectRevert(err);
        vm.prank(a);
        if(cancel) vault.voteCancel(id); else vault.approve(id);
        if(err!=0) return;
        if(cancel) {
            cancels[id][a]=true;
            if(++o.cancels==2){o.canceled=true;cancellations++;}
        } else {
            votes[id][a]=true;
            if(++o.votes==2){o.ready=vm.getBlockTimestamp()+(o.kind==1?14 days:2 days);quorums++;}
        }
    }
    function vote(uint256 seed,uint256 actor,bool cancel) external {
        if(count!=0) _vote(1+seed%count,actor,cancel);
    }
    function _execute(uint256 id) internal {
        Op storage o=ops[id];
        bytes4 err=_error(o);
        if(err==0&&o.votes<2) err=NuvarethiVaultV3.NoQuorum.selector;
        if(err==0&&vm.getBlockTimestamp()<o.ready) err=NuvarethiVaultV3.TooEarly.selector;
        if(err==0&&o.kind==0&&locked) err=NuvarethiVaultV3.Locked.selector;
        bool insufficient=err==0&&o.kind==0&&o.amount>1000 ether-paid;
        if(insufficient) vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector,address(vault),1000 ether-paid,o.amount));
        else if(err!=0) vm.expectRevert(err);
        vm.prank(R);vault.execute(id);
        if(err==NuvarethiVaultV3.Stale.selector) staleRejects++;
        if(err==NuvarethiVaultV3.Expired.selector) expiredRejects++;
        if(err!=0||insufficient) return;
        o.executed=true;
        if(o.kind==0){paid+=o.amount;withdrawals++;}
        else if(o.kind==1){
            for(uint256 i;i<3;i++) if(actors[i]==o.target) actors[i]=o.replacement;
            gen++;rotations++;
        } else {locked=false;epoch++;unlocks++;}
    }
    function execute(uint256 seed) external {if(count!=0)_execute(1+seed%count);}
    function lock() external {
        if(locked)return;
        vm.prank(actors[0]);vault.lock();locked=true;epoch++;
    }
    function advance(uint256 seed) external {
        uint256[5] memory jumps=[uint256(1),1 days,2 days,7 days,14 days];
        vm.warp(vm.getBlockTimestamp()+jumps[seed%5]);
    }
    function boundary(uint256 seed,uint256 mode) external {
        if(count==0)return;
        Op storage o=ops[1+seed%count];
        uint256 t=o.ready==0?o.created+7 days:o.ready;
        uint256 m=mode%4;
        t=m==0?t-1:m==1?t:m==2?t+1:t+7 days+1;
        if(t>=vm.getBlockTimestamp())vm.warp(t);
    }
    // Directed lifecycle complements arbitrary interleaving and records real completions.
    function lifecycle(uint256 seed) external {
        uint8 k=uint8(seed%3);
        if(k==0&&locked)return;
        if(k==2&&!locked){vm.prank(actors[0]);vault.lock();locked=true;epoch++;}
        uint256 id=_propose(k,seed,k==0?1 ether:0);
        _vote(id,0,false);_vote(id,1,false);
        _vote(id,2,true);
        vm.warp(ops[id].ready);
        _execute(id);
    }
    // Exercise cancellation even while locked, then prove fresh rotation remains live.
    function directedCancelLifecycle(uint256 seed) external {
        uint8 kind = !locked && seed % 2 == 0 ? 0 : 1;
        uint256 id = _propose(kind,seed,kind == 0 ? 1 ether : 0);
        _vote(id,0,false);
        _vote(id,1,false);
        assertModel();
        _vote(id,0,true);
        assertEq(ops[id].cancels,1);
        assertFalse(ops[id].canceled);
        assertModel();
        _vote(id,0,true); // exact DuplicateVote expected by model
        assertEq(ops[id].cancels,1);
        assertModel();
        _vote(id,1,true);
        assertEq(ops[id].cancels,2);
        assertTrue(ops[id].canceled);
        vm.warp(ops[id].ready);
        _execute(id); // exact Closed expected even after timelock
        assertFalse(ops[id].executed);
        assertModel();
        uint256 fresh = _propose(1,seed,0);
        _vote(fresh,0,false);
        _vote(fresh,1,false);
        vm.warp(ops[fresh].ready);
        uint256 beforeGen = gen;
        _execute(fresh);
        assertTrue(ops[fresh].executed);
        assertEq(gen,beforeGen+1);
        assertModel();
    }
    function assertModel() public view {
        assertEq(token.totalSupply(),1000 ether);
        assertEq(token.balanceOf(address(vault)),1000 ether-paid);
        assertEq(token.balanceOf(R),paid);
        assertEq(vault.generation(),gen);
        assertEq(vault.withdrawalEpoch(),epoch);
        assertEq(vault.locked(),locked);
        assertEq(vault.nonce(),count);
        for(uint256 i;i<3;i++)assertEq(vault.signers(i),actors[i]);
        for(uint256 id=1;id<=count;id++){
            Op storage o=ops[id];
            (NuvarethiVaultV3.Kind k,address t,address r,uint256 a,uint256 g,uint256 e,uint256 c,uint256 ready,uint8 v,uint8 cv,bool canceled,bool executed)=vault.operations(id);
            assertEq(uint256(k),o.kind);assertEq(t,o.target);assertEq(r,o.replacement);
            assertEq(a,o.amount);assertEq(g,o.generation);assertEq(e,o.ep);
            assertEq(c,o.created);assertEq(ready,o.ready);assertEq(v,o.votes);assertEq(cv,o.cancels);
            assertEq(canceled,o.canceled);assertEq(executed,o.executed);
        }
    }
}
contract NuvarethiRescueV3Invariant is StdInvariant,Test {
    NuvarethiRescueV3Handler internal handler;
    function setUp() public {
        handler=new NuvarethiRescueV3Handler();handler.initialize();
        bytes4[] memory s=new bytes4[](8);
        s[0]=handler.propose.selector;s[1]=handler.vote.selector;s[2]=handler.execute.selector;
        s[3]=handler.lock.selector;s[4]=handler.advance.selector;s[5]=handler.boundary.selector;s[6]=handler.lifecycle.selector;
        s[7]=handler.directedCancelLifecycle.selector;
        targetContract(address(handler));targetSelector(FuzzSelector(address(handler),s));
    }
    function invariant_RecoveryModel() public view {handler.assertModel();}
    function afterInvariant() public {
        emit log_named_uint("completed withdrawals",handler.withdrawals());
        emit log_named_uint("completed rotations",handler.rotations());
        emit log_named_uint("completed unlocks",handler.unlocks());
        emit log_named_uint("cancellations",handler.cancellations());
        emit log_named_uint("quorums",handler.quorums());
        emit log_named_uint("stale rejects",handler.staleRejects());
        emit log_named_uint("expired rejects",handler.expiredRejects());
    }
}

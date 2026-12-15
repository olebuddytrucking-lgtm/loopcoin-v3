// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {IssuanceController as I} from "../src/IssuanceController.sol";
import {CommunityTreasury as T} from "../src/CommunityTreasury.sol";
import {MembershipRegistry as M} from "../src/MembershipRegistry.sol";
import {MemberGovernor as G} from "../src/MemberGovernor.sol";
import {RewardDistributor as D} from "../src/RewardDistributor.sol";
import {NuvarethiKeyRegistry as R} from "../src/nuvarethikey/NuvarethiKeyRegistry.sol";
import {NuvarethiKeyAccount as A} from "../src/nuvarethikey/NuvarethiKeyAccount.sol";
import {NuvarethiKeyPolicy as P} from "../src/nuvarethikey/NuvarethiKeyPolicy.sol";
import {NuvarethiLimit as L} from "../src/NuvarethiLimit.sol";
import {NuvarethiVaultV3 as V} from "../src/NuvarethiVaultV3.sol";
import {Base64} from "../lib/nuvarethikey-crypto/contracts/utils/Base64.sol";

// Test-only shared-token fixture. No production deployment or real-value transfers.
contract Gate7DIntegratedAdversarialTest is Test {
    NuvarethiToken token;
    I issuer;
    T treasury;
    M members;
    G governor;
    D rewards;
    R registry;
    A account;
    P policy;
    L limit;
    V vault;

    address constant ALICE=address(0xA11CE);
    address constant BOB=address(0xB0B);
    address constant CAROL=address(0xCA11);
    address constant EMERGENCY=address(0xE911);
    address constant RELAY=address(0xBAD);
    address constant INIT=address(0x1001);
    uint256 constant N=0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551;
    uint256 constant X1=0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296;
    uint256 constant Y1=0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5;
    bytes32 constant CREDENTIAL=bytes32(uint256(1));
    bytes32 constant ISSUE=keccak256("integrated issuance");
    bytes32 constant VAULT_GRANT=keccak256("vault funding");
    bytes32 constant LIMIT_GRANT=keccak256("limit funding");
    bytes32 constant REWARD_GRANT=keccak256("reward funding");
    bytes32 constant PROGRAM=keccak256("integrated reward");
    bytes32 constant PURPOSE=keccak256("test only");

    struct CredentialSnapshot { uint256 nonce; uint256 epoch; bytes32 records; }
    struct VaultSnapshot { bytes32 security; bytes32 operations; }
    struct SpendingSnapshot { uint256 spent; uint256 lastPayment; bool locked; uint256 balance; }
    struct GovernanceSnapshot { bytes32 membership; bytes32 proposals; }
    struct TreasuryAndIssuanceSnapshot { bytes32 issuance; bytes32 grants; bytes32 balances; }
    struct RewardsSnapshot { bytes32 program; bytes32 claims; }

    function setUp() public {
        token=new NuvarethiToken(1000 ether,address(this));
        members=new M(address(this));
        members.setRegistrar(address(this),true);
        members.approveMember(ALICE);members.approveMember(BOB);members.approveMember(CAROL);
        vm.roll(block.number+1);
        governor=new G(members,1 days,2 days,5000,2);
        treasury=new T(token,address(this));
        issuer=new I(token,address(treasury),100 ether,address(this));
        token.sealIssuer(address(issuer));
        issuer.grantRole(issuer.GOVERNANCE_ROLE(),address(governor));
        issuer.grantRole(issuer.EMERGENCY_ROLE(),EMERGENCY);
        treasury.grantRole(treasury.GOVERNANCE_ROLE(),address(governor));
        treasury.grantRole(treasury.EMERGENCY_ROLE(),EMERGENCY);
        rewards=new D(token,members,address(treasury),address(governor));
        registry=new R();
        address predicted=vm.computeCreateAddress(address(this),vm.getNonce(address(this))+3);
        limit=new L(token,predicted,5 ether,10 ether);
        vault=new V(token,[predicted,BOB,CAROL]);
        policy=new P(limit,vault,registry);
        A.Enrollment memory e=A.Enrollment(INIT,CREDENTIAL,X1,Y1,1,block.timestamp+1 days);
        account=new A(registry,policy,"nuvarethi.example","https://nuvarethi.example",keccak256(abi.encode(e)),predicted);
        A.Assertion memory q=proof(account.enrollmentChallenge());
        vm.prank(INIT);account.enrollInitialCredential(e,q);
        assertEq(address(account),predicted);
        assertEq(registry.accountKeyEpoch(address(account)),1);
        assertEq(token.totalSupply(),0);
        conserved();
    }

    // Public test key only, identical signing convention to Gate 7B.
    function proof(bytes32 challenge) internal returns(A.Assertion memory q) {
        q.authenticatorData=abi.encodePacked(sha256("nuvarethi.example"),bytes1(0x05),uint32(1));
        q.clientDataJSON=string.concat('{"type":"webauthn.get","challenge":"',Base64.encodeURL(abi.encodePacked(challenge)),'","origin":"https://nuvarethi.example","crossOrigin":false}');
        (bytes32 rr,bytes32 ss)=vm.signP256(1,sha256(abi.encodePacked(q.authenticatorData,sha256(bytes(q.clientDataJSON)))));
        q.r=uint256(rr);q.s=uint256(ss);
        if(q.s>N/2)q.s=N-q.s;
    }
    function intent(address target,bytes memory data) internal view returns(A.Intent memory) {
        bool isVault=target==address(vault);
        return A.Intent(address(account),CREDENTIAL,target,data,registry.nonces(address(account)),block.timestamp+1 days,
            P.IntentEpochs(registry.accountKeyEpoch(address(account)),isVault?vault.generation():0,isVault?vault.withdrawalEpoch():0));
    }
    function sign(A.Intent memory i) internal returns(A.Assertion memory) {
        (,bytes32 h)=policy.classifyAndHash(address(account),i.target,i.data,i.epochs);
        return proof(account.hashIntent(i,h));
    }
    function signedCall(address target,bytes memory data) internal returns(bytes memory out) {
        A.Intent memory i=intent(target,data);A.Assertion memory q=sign(i);
        uint256 beforeNonce=registry.nonces(address(account));
        vm.prank(RELAY);out=account.executeWithPasskey(i,q);
        assertEq(registry.nonces(address(account)),beforeNonce+1);
        conserved();
    }
    function tracked() internal view returns(address[17] memory a) {
        a=[ALICE,BOB,CAROL,EMERGENCY,RELAY,INIT,address(this),address(token),address(issuer),
            address(treasury),address(members),address(governor),address(rewards),address(registry),
            address(account),address(limit),address(vault)];
    }
    function conserved() internal view {
        address[17] memory a=tracked();uint256 sum;
        for(uint256 j;j<a.length;j++)sum+=token.balanceOf(a[j]);
        assertEq(token.totalSupply(),sum,"shared token conservation");
        assertLe(token.totalSupply(),token.cap());
        assertLe(issuer.mintedInEpoch(issuer.currentPeriod()),issuer.annualIssuanceLimit());
        assertLe(rewards.reserved(),token.balanceOf(address(rewards)));
    }
    function credentialSnapshot() internal view returns(CredentialSnapshot memory s) {
        address a=address(account);
        s.nonce=registry.nonces(a);s.epoch=registry.accountKeyEpoch(a);
        (bool exists,bool active,uint256 x,uint256 y)=registry.getCredential(a,CREDENTIAL);
        s.records=keccak256(abi.encode(exists,active,x,y,registry.activeCredentialCount(a),account.initialized()));
    }
    function vaultSnapshot() internal view returns(VaultSnapshot memory s) {
        s.security=keccak256(abi.encode(vault.nonce(),vault.generation(),vault.withdrawalEpoch(),vault.locked(),
            vault.signers(0),vault.signers(1),vault.signers(2),token.balanceOf(address(vault))));
        address[17] memory a=tracked();
        for(uint256 id=1;id<=vault.nonce();id++){
            (bool ok,bytes memory out)=address(vault).staticcall(abi.encodeWithSignature("operations(uint256)",id));
            require(ok,"vault getter");
            s.operations=keccak256(abi.encode(s.operations,id,out));
            for(uint256 j;j<a.length;j++)s.operations=keccak256(abi.encode(s.operations,vault.approved(id,a[j]),vault.cancelApproved(id,a[j])));
        }
    }
    function spendingSnapshot() internal view returns(SpendingSnapshot memory) {
        return SpendingSnapshot(limit.spent(),limit.lastPayment(),limit.locked(),token.balanceOf(address(limit)));
    }
    function governanceSnapshot() internal view returns(GovernanceSnapshot memory s) {
        address[17] memory a=tracked();s.membership=keccak256(abi.encode(members.activeMemberCount()));
        for(uint256 j;j<a.length;j++)s.membership=keccak256(abi.encode(s.membership,members.statusOf(a[j]),
            members.hasRole(members.REGISTRAR_ROLE(),a[j]),members.hasRole(members.DEFAULT_ADMIN_ROLE(),a[j])));
        s.proposals=keccak256(abi.encode(governor.proposalCount()));
        for(uint256 id=1;id<=governor.proposalCount();id++){
            G.Proposal memory p=governor.proposal(id);
            s.proposals=keccak256(abi.encode(s.proposals,p,members.activeMemberCountAt(p.snapshot)));
            for(uint256 j;j<a.length;j++)s.proposals=keccak256(abi.encode(s.proposals,governor.hasVoted(id,a[j]),members.isActiveMemberAt(a[j],p.snapshot)));
        }
    }
    function treasurySnapshot() internal view returns(TreasuryAndIssuanceSnapshot memory s) {
        s.issuance=keccak256(abi.encode(issuer.currentPeriod(),issuer.mintedInEpoch(issuer.currentPeriod()),
            issuer.annualIssuanceLimit(),issuer.issuancePaused(),issuer.executedIssuances(ISSUE),token.totalSupply()));
        s.grants=keccak256(abi.encode(treasury.grantsPaused(),treasury.executedGrants(VAULT_GRANT),
            treasury.executedGrants(LIMIT_GRANT),treasury.executedGrants(REWARD_GRANT)));
        address[17] memory a=tracked();
        for(uint256 j;j<a.length;j++){
            s.balances=keccak256(abi.encode(s.balances,a[j],token.balanceOf(a[j])));
            s.issuance=keccak256(abi.encode(s.issuance,issuer.hasRole(issuer.GOVERNANCE_ROLE(),a[j]),
                issuer.hasRole(issuer.EMERGENCY_ROLE(),a[j]),token.hasRole(token.ISSUER_ROLE(),a[j])));
            s.grants=keccak256(abi.encode(s.grants,treasury.hasRole(treasury.GOVERNANCE_ROLE(),a[j]),treasury.hasRole(treasury.EMERGENCY_ROLE(),a[j])));
        }
    }
    function rewardsSnapshot() internal view returns(RewardsSnapshot memory s) {
        (bytes32 root,uint256 remaining,uint64 expiry,bool closed)=rewards.programs(PROGRAM);
        s.program=keccak256(abi.encode(root,remaining,expiry,closed,rewards.reserved(),token.balanceOf(address(rewards))));
        address[17] memory a=tracked();
        for(uint256 j;j<a.length;j++)s.claims=keccak256(abi.encode(s.claims,rewards.claimed(PROGRAM,a[j]),rewards.hasRole(rewards.DEFAULT_ADMIN_ROLE(),a[j])));
    }
    function snapshot() internal view returns(bytes32 h) {
        h=keccak256(abi.encode(credentialSnapshot()));
        h=keccak256(abi.encode(h,vaultSnapshot()));
        h=keccak256(abi.encode(h,spendingSnapshot()));
        h=keccak256(abi.encode(h,governanceSnapshot()));
        h=keccak256(abi.encode(h,treasurySnapshot()));
        h=keccak256(abi.encode(h,rewardsSnapshot()));
    }
    function reject(address caller,address target,bytes memory data,bytes memory reason) internal {
        bytes32 beforeState=snapshot();
        vm.prank(caller);(bool ok,bytes memory out)=target.call(data);
        assertFalse(ok,"unexpected success");assertEq(out,reason,"unexpected revert");
        assertEq(snapshot(),beforeState,"cross-module rollback drift");conserved();
    }
    function prepare(address target,bytes memory data) internal returns(uint256 id) {
        vm.prank(ALICE);id=governor.propose(target,data,keccak256(data));
        vm.prank(ALICE);governor.castVote(id,true);
        vm.prank(BOB);governor.castVote(id,true);
        vm.warp(governor.proposal(id).end);
        vm.prank(RELAY);governor.queue(id);
        vm.warp(governor.proposal(id).eta);
    }
    function govern(address target,bytes memory data) internal returns(uint256 id) {
        id=prepare(target,data);
        vm.prank(RELAY);governor.execute(id);
        assertTrue(governor.proposal(id).executed);conserved();
    }
    function fund(address target,bytes32 id,uint256 amount) internal {
        govern(address(issuer),abi.encodeCall(I.issueBudget,(ISSUE,100 ether)));
        assertEq(token.totalSupply(),100 ether);
        assertEq(issuer.mintedInEpoch(issuer.currentPeriod()),100 ether);
        assertTrue(issuer.executedIssuances(ISSUE));
        govern(address(treasury),abi.encodeCall(T.releaseGrant,(id,target,amount,PURPOSE)));
        assertEq(token.balanceOf(target),amount);
        assertEq(token.balanceOf(address(treasury)),100 ether-amount);
        assertTrue(treasury.executedGrants(id));
    }

    // 7D-01: Only real governance execution issues/funds; the passkey is a vault signer.
    function test_GovernanceFundedVaultLifecycle() public {
        fund(address(vault),VAULT_GRANT,30 ether);
        uint256 id=abi.decode(signedCall(address(vault),abi.encodeCall(V.proposeWithdrawal,(ALICE,8 ether))),(uint256));
        signedCall(address(vault),abi.encodeCall(V.approve,(id)));
        reject(RELAY,address(vault),abi.encodeCall(V.execute,(id)),abi.encodeWithSelector(V.NoQuorum.selector));
        vm.prank(BOB);vault.approve(id);
        reject(RELAY,address(vault),abi.encodeCall(V.execute,(id)),abi.encodeWithSelector(V.TooEarly.selector));
        vm.warp(block.timestamp+vault.WITHDRAWAL_DELAY());
        vm.prank(RELAY);vault.execute(id);
        assertEq(token.balanceOf(ALICE),8 ether);assertEq(token.balanceOf(address(vault)),22 ether);
        assertEq(token.balanceOf(address(treasury)),70 ether);assertEq(registry.nonces(address(account)),2);
        reject(RELAY,address(vault),abi.encodeCall(V.execute,(id)),abi.encodeWithSelector(V.Closed.selector));
        conserved();
    }

    // 7D-02: Funding cannot increase the single or cumulative limit.
    function test_GovernanceFundedSpendingLimit() public {
        fund(address(limit),LIMIT_GRANT,40 ether);
        signedCall(address(limit),abi.encodeCall(L.pay,(ALICE,5 ether)));
        signedCall(address(limit),abi.encodeCall(L.pay,(BOB,5 ether)));
        A.Intent memory i=intent(address(limit),abi.encodeCall(L.pay,(CAROL,1 ether)));
        A.Assertion memory q=sign(i);
        reject(RELAY,address(account),abi.encodeCall(A.executeWithPasskey,(i,q)),
            abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,bytes("")));
        i=intent(address(limit),abi.encodeCall(L.pay,(CAROL,6 ether)));q=sign(i);
        reject(RELAY,address(account),abi.encodeCall(A.executeWithPasskey,(i,q)),
            abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,bytes("")));
        assertEq(limit.spent(),10 ether);assertEq(token.balanceOf(address(limit)),30 ether);
        assertEq(token.balanceOf(ALICE),5 ether);assertEq(token.balanceOf(BOB),5 ether);
        assertEq(token.balanceOf(CAROL),0);assertEq(registry.nonces(address(account)),2);
        conserved();
    }

    function forbidden(address target,bytes memory data) internal {
        A.Intent memory i=intent(address(limit),abi.encodeCall(L.pay,(ALICE,1 ether)));
        // Genuine assertion for permitted action, then substitute forbidden destination/payload.
        // Policy rejects the target before authentication or nonce consumption.
        A.Assertion memory q=sign(i);i.target=target;i.data=data;
        reject(RELAY,address(account),abi.encodeCall(A.executeWithPasskey,(i,q)),abi.encodeWithSelector(P.InvalidTarget.selector));
    }
    // 7D-03: No passkey routing to community governance or bookkeeping entry points.
    function test_PasskeyCannotTargetCommunityModules() public {
        forbidden(address(governor),abi.encodeCall(G.castVote,(1,true)));
        forbidden(address(members),abi.encodeCall(M.approveMember,(RELAY)));
        forbidden(address(issuer),abi.encodeCall(I.issueBudget,(ISSUE,1 ether)));
        forbidden(address(treasury),abi.encodeCall(T.releaseGrant,(VAULT_GRANT,RELAY,1 ether,PURPOSE)));
        forbidden(address(rewards),abi.encodeCall(D.claim,(PROGRAM,1 ether,new bytes32[](0))));
        assertEq(registry.nonces(address(account)),0);assertEq(token.totalSupply(),0);
        conserved();
    }

    // 7D-04: A successful vote cannot grant signer capability; execute is only a relay.
    function test_GovernorCannotBypassVaultSigners() public {
        fund(address(vault),VAULT_GRANT,30 ether);
        bytes memory withdraw=abi.encodeCall(V.proposeWithdrawal,(ALICE,8 ether));
        // Direct call checks the exact underlying selector. Governor wraps failures in bare require.
        reject(address(governor),address(vault),withdraw,abi.encodeWithSelector(V.NotSigner.selector));
        uint256 bad=prepare(address(vault),withdraw);
        reject(RELAY,address(governor),abi.encodeCall(G.execute,(bad)),bytes(""));
        assertFalse(governor.proposal(bad).executed);assertEq(vault.nonce(),0);
        vm.prank(BOB);uint256 operation=vault.proposeWithdrawal(ALICE,8 ether);
        uint256 relayProposal=prepare(address(vault),abi.encodeCall(V.execute,(operation)));
        reject(RELAY,address(vault),abi.encodeCall(V.execute,(operation)),abi.encodeWithSelector(V.NoQuorum.selector));
        reject(RELAY,address(governor),abi.encodeCall(G.execute,(relayProposal)),bytes(""));
        vm.prank(BOB);vault.approve(operation);
        signedCall(address(vault),abi.encodeCall(V.approve,(operation)));
        reject(RELAY,address(governor),abi.encodeCall(G.execute,(relayProposal)),bytes(""));
        vm.warp(block.timestamp+vault.WITHDRAWAL_DELAY());
        vm.prank(RELAY);governor.execute(relayProposal);
        assertTrue(governor.proposal(relayProposal).executed);
        assertEq(token.balanceOf(ALICE),8 ether);assertEq(token.balanceOf(address(vault)),22 ether);
        assertEq(registry.nonces(address(account)),1);
        reject(RELAY,address(governor),abi.encodeCall(G.execute,(relayProposal)),bytes(""));
        conserved();
    }
}

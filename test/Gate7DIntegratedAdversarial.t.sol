// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/IAccessControl.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {IssuanceController as I} from "../src/IssuanceController.sol";
import {CommunityTreasury as T} from "../src/CommunityTreasury.sol";
import {MembershipRegistry as M} from "../src/MembershipRegistry.sol";
import {MemberGovernor as G} from "../src/MemberGovernor.sol";
import {RewardDistributor as D} from "../src/RewardDistributor.sol";
import {NuvarethiKeyRegistry as R} from "../src/nuvarethikey/NuvarethiKeyRegistry.sol";
import {NuvarethiKeyAccount as A} from "../src/nuvarethikey/NuvarethiKeyAccount.sol";
import {NuvarethiKeyPolicy as P} from "../src/nuvarethikey/NuvarethiKeyPolicy.sol";
import {NuvarethiKeyVerifier as W} from "../src/nuvarethikey/NuvarethiKeyVerifier.sol";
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

    struct AccountCredential { address owner; bytes32 credentialId; }
    struct ProgramBeneficiary { bytes32 programId; address beneficiary; }
    struct AttemptedIds {
        bytes32[] issuanceIds; uint256[] issuanceEpochs; bytes32[] grantIds;
        bytes32[] programIds; uint256[] proposalIds; uint256[] operationIds;
    }
    AttemptedIds internal attempted;
    AccountCredential[] internal trackedCredentials;
    ProgramBeneficiary[] internal trackedBeneficiaries;
    mapping(address=>mapping(bytes32=>bool)) internal seenAccountCred;
    mapping(bytes32=>mapping(address=>bool)) internal seenProgramBeneficiary;
    mapping(bytes32=>bool) internal seenIssues;
    mapping(bytes32=>bool) internal seenGrants;
    mapping(bytes32=>bool) internal seenPrograms;
    mapping(uint256=>bool) internal seenEpochs;
    mapping(uint256=>bool) internal seenProposals;
    mapping(uint256=>bool) internal seenOperations;

    function trackCredential(address owner,bytes32 id) internal {
        if(!seenAccountCred[owner][id]){
            seenAccountCred[owner][id]=true;
            trackedCredentials.push(AccountCredential(owner,id));
        }
    }
    function trackBeneficiary(bytes32 id,address beneficiary) internal {
        if(!seenProgramBeneficiary[id][beneficiary]){
            seenProgramBeneficiary[id][beneficiary]=true;
            trackedBeneficiaries.push(ProgramBeneficiary(id,beneficiary));
        }
    }
    function trackProgram(bytes32 id) internal {
        if(!seenPrograms[id]){
            seenPrograms[id]=true;attempted.programIds.push(id);
            address[17] memory a=tracked();
            for(uint256 j;j<a.length;j++)trackBeneficiary(id,a[j]);
        }
    }
    function trackIssue(bytes32 id) internal {
        if(!seenIssues[id]){seenIssues[id]=true;attempted.issuanceIds.push(id);}
    }
    function trackEpoch(uint256 epoch) internal {
        if(!seenEpochs[epoch]){seenEpochs[epoch]=true;attempted.issuanceEpochs.push(epoch);}
    }
    function trackGrant(bytes32 id) internal {
        if(!seenGrants[id]){seenGrants[id]=true;attempted.grantIds.push(id);}
    }
    function trackProposal(uint256 id) internal {
        if(!seenProposals[id]){seenProposals[id]=true;attempted.proposalIds.push(id);}
    }
    function trackOperation(uint256 id) internal {
        if(!seenOperations[id]){seenOperations[id]=true;attempted.operationIds.push(id);}
    }
    function downstreamError(bytes memory inner) internal pure returns(bytes memory) {
        return abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,inner);
    }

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
        trackCredential(address(account),CREDENTIAL);
        trackIssue(ISSUE);trackEpoch(issuer.currentPeriod());
        trackGrant(VAULT_GRANT);trackGrant(LIMIT_GRANT);trackGrant(REWARD_GRANT);
        trackProgram(PROGRAM);trackProposal(1);trackOperation(1);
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
        trackCredential(address(account),CREDENTIAL);
        if(target==address(vault))trackOperation(vault.nonce()+1);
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
        uint256 programSum;
        for(uint256 j;j<attempted.programIds.length;j++){
            (,uint256 remaining,,)=rewards.programs(attempted.programIds[j]);
            programSum+=remaining;
        }
        assertEq(rewards.reserved(),programSum,"tracked reward reservations");
    }
    function credentialSnapshot() internal view returns(CredentialSnapshot memory s) {
        address a=address(account);
        s.nonce=registry.nonces(a);s.epoch=registry.accountKeyEpoch(a);
        s.records=keccak256(abi.encode(account.initialized()));
        for(uint256 j;j<trackedCredentials.length;j++){
            AccountCredential memory t=trackedCredentials[j];
            (bool exists,bool active,uint256 x,uint256 y)=registry.getCredential(t.owner,t.credentialId);
            s.records=keccak256(abi.encode(s.records,t.owner,t.credentialId,exists,active,x,y));
            s.records=keccak256(abi.encode(s.records,registry.activeCredentialCount(t.owner),
                registry.accountKeyEpoch(t.owner),registry.nonces(t.owner)));
        }
    }
    function vaultSnapshot() internal view returns(VaultSnapshot memory s) {
        s.security=keccak256(abi.encode(vault.nonce(),vault.generation(),vault.withdrawalEpoch(),vault.locked(),
            vault.signers(0),vault.signers(1),vault.signers(2),token.balanceOf(address(vault))));
        address[17] memory a=tracked();
        for(uint256 k;k<attempted.operationIds.length;k++){
            uint256 id=attempted.operationIds[k];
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
        for(uint256 k;k<attempted.proposalIds.length;k++){
            uint256 id=attempted.proposalIds[k];
            G.Proposal memory p=governor.proposal(id);
            s.proposals=keccak256(abi.encode(s.proposals,id,p));
            if(p.target!=address(0))s.proposals=keccak256(abi.encode(s.proposals,members.activeMemberCountAt(p.snapshot)));
            for(uint256 j;j<a.length;j++){
                s.proposals=keccak256(abi.encode(s.proposals,governor.hasVoted(id,a[j])));
                if(p.target!=address(0))s.proposals=keccak256(abi.encode(s.proposals,members.isActiveMemberAt(a[j],p.snapshot)));
            }
        }
    }
    function treasurySnapshot() internal view returns(TreasuryAndIssuanceSnapshot memory s) {
        s.issuance=keccak256(abi.encode(issuer.currentPeriod(),issuer.mintedInEpoch(issuer.currentPeriod()),
            issuer.annualIssuanceLimit(),issuer.issuancePaused(),token.totalSupply(),token.issuerSealed()));
        for(uint256 j;j<attempted.issuanceIds.length;j++){
            bytes32 id=attempted.issuanceIds[j];
            s.issuance=keccak256(abi.encode(s.issuance,id,issuer.executedIssuances(id)));
        }
        for(uint256 j;j<attempted.issuanceEpochs.length;j++){
            uint256 e=attempted.issuanceEpochs[j];s.issuance=keccak256(abi.encode(s.issuance,e,issuer.mintedInEpoch(e)));
        }
        s.grants=keccak256(abi.encode(treasury.grantsPaused()));
        for(uint256 j;j<attempted.grantIds.length;j++){
            bytes32 id=attempted.grantIds[j];s.grants=keccak256(abi.encode(s.grants,id,treasury.executedGrants(id)));
        }
        address[17] memory a=tracked();
        for(uint256 j;j<a.length;j++){
            s.balances=keccak256(abi.encode(s.balances,a[j],token.balanceOf(a[j])));
            s.issuance=keccak256(abi.encode(s.issuance,issuer.hasRole(issuer.GOVERNANCE_ROLE(),a[j]),
                issuer.hasRole(issuer.EMERGENCY_ROLE(),a[j]),token.hasRole(token.ISSUER_ROLE(),a[j])));
            s.grants=keccak256(abi.encode(s.grants,treasury.hasRole(treasury.GOVERNANCE_ROLE(),a[j]),treasury.hasRole(treasury.EMERGENCY_ROLE(),a[j])));
        }
    }
    function rewardProgramSnapshot() internal view returns(bytes32 h) {
        h=keccak256(abi.encode(rewards.reserved(),token.balanceOf(address(rewards)),token.balanceOf(address(treasury))));
        for(uint256 j;j<attempted.programIds.length;j++){
            bytes32 id=attempted.programIds[j];
            (bytes32 root,uint256 remaining,uint64 expiry,bool closed)=rewards.programs(id);
            h=keccak256(abi.encode(h,id,root,remaining,expiry,closed));
        }
    }
    function rewardsSnapshot() internal view returns(RewardsSnapshot memory s) {
        s.program=rewardProgramSnapshot();
        for(uint256 j;j<trackedBeneficiaries.length;j++){
            ProgramBeneficiary memory b=trackedBeneficiaries[j];
            s.claims=keccak256(abi.encode(s.claims,b.programId,b.beneficiary,
                rewards.claimed(b.programId,b.beneficiary),token.balanceOf(b.beneficiary)));
        }
        address[17] memory a=tracked();
        for(uint256 j;j<a.length;j++)s.claims=keccak256(abi.encode(s.claims,rewards.hasRole(rewards.DEFAULT_ADMIN_ROLE(),a[j])));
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
        trackEpoch(issuer.currentPeriod());
        bytes32 beforeState=snapshot();
        vm.prank(caller);(bool ok,bytes memory out)=target.call(data);
        assertFalse(ok,"unexpected success");assertEq(out,reason,"unexpected revert");
        assertEq(snapshot(),beforeState,"cross-module rollback drift");conserved();
    }
    function prepare(address target,bytes memory data) internal returns(uint256 id) {
        trackProposal(governor.proposalCount()+1);trackEpoch(issuer.currentPeriod());
        vm.prank(ALICE);id=governor.propose(target,data,keccak256(data));
        vm.prank(ALICE);governor.castVote(id,true);
        vm.prank(BOB);governor.castVote(id,true);
        vm.warp(governor.proposal(id).end);
        vm.prank(RELAY);governor.queue(id);
        vm.warp(governor.proposal(id).eta);
        trackEpoch(issuer.currentPeriod());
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
            downstreamError(bytes("")));
        i=intent(address(limit),abi.encodeCall(L.pay,(CAROL,6 ether)));q=sign(i);
        reject(RELAY,address(account),abi.encodeCall(A.executeWithPasskey,(i,q)),
            downstreamError(bytes("")));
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
        trackOperation(vault.nonce()+1);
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

    function grant(bytes32 id,address recipient,uint256 amount) internal {
        trackGrant(id);
        govern(address(treasury),abi.encodeCall(T.releaseGrant,(id,recipient,amount,PURPOSE)));
        assertTrue(treasury.executedGrants(id));
    }
    function readOperation(uint256 id) internal view returns(V.Operation memory o) {
        (bool ok,bytes memory out)=address(vault).staticcall(abi.encodeWithSignature("operations(uint256)",id));
        require(ok,"operation getter");
        o=abi.decode(out,(V.Operation));
    }
    function approvedWithdrawal(address recipient,uint256 amount) internal returns(uint256 id) {
        trackOperation(vault.nonce()+1);
        id=abi.decode(signedCall(address(vault),abi.encodeCall(V.proposeWithdrawal,(recipient,amount))),(uint256));
        signedCall(address(vault),abi.encodeCall(V.approve,(id)));
        vm.prank(BOB);vault.approve(id);
        V.Operation memory o=readOperation(id);
        assertEq(o.votes,2);assertEq(o.ready,block.timestamp+vault.WITHDRAWAL_DELAY());
        conserved();
    }
    function rejectSigned(address target,bytes memory data,bytes memory expected) internal {
        trackCredential(address(account),CREDENTIAL);
        if(target==address(vault))trackOperation(vault.nonce()+1);
        A.Intent memory i=intent(target,data);A.Assertion memory q=sign(i);
        reject(RELAY,address(account),abi.encodeCall(A.executeWithPasskey,(i,q)),expected);
    }

    // 7D-05: Funding cannot change a quorum-anchored withdrawal deadline.
    function test_UnderfundedVaultRetryAndExpiry() public {
        fund(address(vault),VAULT_GRANT,2 ether);
        uint256 id=approvedWithdrawal(ALICE,8 ether);
        V.Operation memory original=readOperation(id);
        uint256 deadline=original.ready+vault.WINDOW();
        vm.warp(original.ready);
        reject(RELAY,address(vault),abi.encodeCall(V.execute,(id)),
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector,address(vault),2 ether,8 ether));
        assertFalse(readOperation(id).executed);
        assertEq(keccak256(abi.encode(readOperation(id))),keccak256(abi.encode(original)));
        grant(keccak256("retry topup"),address(vault),10 ether);
        assertEq(keccak256(abi.encode(readOperation(id))),keccak256(abi.encode(original)));
        assertLe(block.timestamp,deadline);
        // Execute at the inclusive deadline, not at a newly extended timestamp.
        vm.warp(deadline);
        vm.prank(RELAY);vault.execute(id);
        assertTrue(readOperation(id).executed);assertEq(readOperation(id).ready,original.ready);
        assertEq(token.balanceOf(ALICE),8 ether);assertEq(token.balanceOf(address(vault)),4 ether);
        assertEq(token.balanceOf(address(treasury)),88 ether);
        conserved();

        uint256 second=approvedWithdrawal(CAROL,1 ether);
        uint256 secondDeadline=readOperation(second).ready+vault.WINDOW();
        vm.warp(secondDeadline+1);
        reject(RELAY,address(vault),abi.encodeCall(V.execute,(second)),abi.encodeWithSelector(V.Expired.selector));
        assertFalse(readOperation(second).executed);assertEq(token.balanceOf(CAROL),0);
        assertTrue(readOperation(id).executed);conserved();
    }

    // 7D-06: Each emergency control is scoped; vault locking invalidates old epochs.
    function test_EmergencyControlsAreIndependent() public {
        govern(address(issuer),abi.encodeCall(I.issueBudget,(ISSUE,60 ether)));
        grant(VAULT_GRANT,address(vault),20 ether);grant(LIMIT_GRANT,address(limit),20 ether);
        vm.prank(EMERGENCY);issuer.pauseIssuance();
        assertTrue(issuer.issuancePaused());assertFalse(treasury.grantsPaused());
        bytes32 blockedIssue=keccak256("paused issue");
        trackIssue(blockedIssue);
        uint256 ip=prepare(address(issuer),abi.encodeCall(I.issueBudget,(blockedIssue,1 ether)));
        reject(RELAY,address(governor),abi.encodeCall(G.execute,(ip)),bytes(""));
        assertFalse(issuer.executedIssuances(blockedIssue));assertEq(token.totalSupply(),60 ether);
        // Issuance pause does not stop a funded, authorized grant.
        grant(keccak256("grant while issuance paused"),address(limit),1 ether);
        vm.prank(EMERGENCY);treasury.pauseGrants();
        bytes32 blockedGrant=keccak256("paused grant");trackGrant(blockedGrant);
        uint256 gp=prepare(address(treasury),abi.encodeCall(T.releaseGrant,(blockedGrant,ALICE,1 ether,PURPOSE)));
        reject(RELAY,address(governor),abi.encodeCall(G.execute,(gp)),bytes(""));
        assertFalse(treasury.executedGrants(blockedGrant));
        reject(EMERGENCY,address(issuer),abi.encodeCall(I.unpauseIssuance,()),
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector,EMERGENCY,issuer.GOVERNANCE_ROLE()));
        reject(EMERGENCY,address(treasury),abi.encodeCall(T.unpauseGrants,()),
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector,EMERGENCY,treasury.GOVERNANCE_ROLE()));
        // Both pauses leave already-funded spending and vault flows available.
        signedCall(address(limit),abi.encodeCall(L.pay,(ALICE,2 ether)));
        uint256 first=approvedWithdrawal(BOB,3 ether);
        signedCall(address(limit),abi.encodeCall(L.setLocked,(true)));
        rejectSigned(address(limit),abi.encodeCall(L.pay,(ALICE,1 ether)),downstreamError(bytes("")));
        vm.warp(readOperation(first).ready);
        vm.prank(RELAY);vault.execute(first);
        assertEq(token.balanceOf(BOB),3 ether);assertTrue(limit.locked());conserved();

        uint256 stale=approvedWithdrawal(CAROL,1 ether);
        uint256 oldEpoch=vault.withdrawalEpoch();
        uint256 oldGeneration=vault.generation();
        signedCall(address(vault),abi.encodeCall(V.lock,()));
        assertTrue(vault.locked());assertEq(vault.withdrawalEpoch(),oldEpoch+1);
        assertEq(vault.generation(),oldGeneration);
        reject(RELAY,address(vault),abi.encodeCall(V.execute,(stale)),abi.encodeWithSelector(V.Stale.selector));
        rejectSigned(address(vault),abi.encodeCall(V.proposeWithdrawal,(CAROL,1 ether)),
            downstreamError(abi.encodeWithSelector(V.Locked.selector)));
        signedCall(address(limit),abi.encodeCall(L.setLocked,(false)));
        signedCall(address(limit),abi.encodeCall(L.pay,(ALICE,1 ether)));
        assertTrue(issuer.issuancePaused());assertTrue(treasury.grantsPaused());assertTrue(vault.locked());
        assertEq(token.balanceOf(ALICE),3 ether);assertEq(token.balanceOf(CAROL),0);
        assertEq(token.balanceOf(address(vault)),17 ether);assertEq(token.balanceOf(address(limit)),18 ether);
        assertEq(token.balanceOf(address(treasury)),19 ether);assertEq(token.totalSupply(),60 ether);
        conserved();
        // A paused treasury does not independently block authorized issuance.
        govern(address(issuer),abi.encodeCall(I.unpauseIssuance,()));
        assertFalse(issuer.issuancePaused());assertTrue(treasury.grantsPaused());
        govern(address(issuer),abi.encodeCall(I.issueBudget,(blockedIssue,1 ether)));
        assertTrue(issuer.executedIssuances(blockedIssue));
        assertEq(token.totalSupply(),61 ether);assertEq(token.balanceOf(address(treasury)),20 ether);
        conserved();
    }

    // 7D-07: Historical vote eligibility is intentionally distinct from live reward eligibility.
    function test_HistoricalVoteAndLiveRewardEligibility() public {
        fund(address(rewards),REWARD_GRANT,10 ether);
        bytes32 id=keccak256("scoped eligibility reward");trackProgram(id);trackBeneficiary(id,BOB);
        bytes32 root=keccak256(bytes.concat(keccak256(abi.encode(id,BOB,4 ether))));
        uint64 expiry=uint64(block.timestamp+10 days);
        govern(address(rewards),abi.encodeCall(D.createProgram,(id,root,10 ether,expiry)));
        assertEq(rewards.reserved(),10 ether);
        bytes32 nextGrant=keccak256("historical vote grant");trackGrant(nextGrant);
        bytes memory data=abi.encodeCall(T.releaseGrant,(nextGrant,address(vault),1 ether,PURPOSE));
        trackProposal(governor.proposalCount()+1);
        vm.prank(ALICE);uint256 p=governor.propose(address(treasury),data,keccak256(data));
        uint48 snap=governor.proposal(p).snapshot;
        assertTrue(members.isActiveMemberAt(BOB,snap));
        members.suspendMember(BOB);assertFalse(members.isActiveMember(BOB));
        assertTrue(members.isActiveMemberAt(BOB,snap));conserved();
        vm.prank(BOB);governor.castVote(p,true);
        assertTrue(governor.hasVoted(p,BOB));assertEq(governor.proposal(p).yes,1);
        reject(BOB,address(governor),abi.encodeCall(G.castVote,(p,false)),bytes(""));
        bytes memory claimData=abi.encodeCall(D.claim,(id,4 ether,new bytes32[](0)));
        reject(BOB,address(rewards),claimData,bytes(""));
        assertFalse(rewards.claimed(id,BOB));assertEq(rewards.reserved(),10 ether);
        vm.prank(ALICE);governor.castVote(p,true);
        vm.warp(governor.proposal(p).end);vm.prank(RELAY);governor.queue(p);
        vm.warp(governor.proposal(p).eta);vm.prank(RELAY);governor.execute(p);
        assertTrue(governor.proposal(p).executed);assertTrue(treasury.executedGrants(nextGrant));
        assertFalse(members.isActiveMember(BOB));
        members.approveMember(BOB);assertTrue(members.isActiveMember(BOB));
        assertLe(block.timestamp,expiry);
        vm.prank(BOB);rewards.claim(id,4 ether,new bytes32[](0));
        (,uint256 remaining,,bool closed)=rewards.programs(id);
        assertFalse(closed);assertTrue(rewards.claimed(id,BOB));assertEq(remaining,6 ether);
        assertEq(rewards.reserved(),6 ether);assertEq(token.balanceOf(address(rewards)),6 ether);
        assertEq(token.balanceOf(BOB),4 ether);assertEq(token.balanceOf(address(vault)),1 ether);
        assertEq(token.balanceOf(address(treasury)),89 ether);
        reject(BOB,address(rewards),claimData,bytes(""));
        conserved();
    }

    // 7D-08: Keep each assertion fresh in every dimension except the one being tested.
    function rejectIntent(A.Intent memory i,A.Assertion memory q,bytes memory expected) internal {
        trackCredential(i.account,i.credentialId);
        reject(RELAY,address(account),abi.encodeCall(A.executeWithPasskey,(i,q)),expected);
    }
    function executeIntent(A.Intent memory i,A.Assertion memory q) internal {
        uint256 beforeNonce=registry.nonces(address(account));
        vm.prank(RELAY);account.executeWithPasskey(i,q);
        assertEq(registry.nonces(address(account)),beforeNonce+1);
        conserved();
    }
    function replayNonceAndChain(uint256 executedProposal,uint256 duplicateProposal) internal {
        // The duplicated grant is already queued while the signed payment remains unused.
        A.Intent memory i=intent(address(limit),abi.encodeCall(L.pay,(ALICE,2 ether)));
        A.Assertion memory q=sign(i);
        reject(RELAY,address(governor),abi.encodeCall(G.execute,(duplicateProposal)),bytes(""));
        assertFalse(governor.proposal(duplicateProposal).executed);
        assertTrue(treasury.executedGrants(LIMIT_GRANT));
        executeIntent(i,q);
        assertEq(token.balanceOf(ALICE),2 ether);
        assertEq(limit.spent(),2 ether);
        rejectIntent(i,q,abi.encodeWithSelector(A.InvalidNonce.selector));
        reject(RELAY,address(governor),abi.encodeCall(G.execute,(executedProposal)),bytes(""));
        assertTrue(governor.proposal(executedProposal).executed);

        // A genuinely unused assertion fails on another chain, but still works on its own chain.
        i=intent(address(limit),abi.encodeCall(L.pay,(BOB,1 ether)));q=sign(i);
        uint256 originalChain=this.currentTestChainId();
        bytes32 originalDomain=account.domainSeparator();
        vm.chainId(originalChain==31337?31338:31337);
        assertTrue(account.domainSeparator()!=originalDomain);
        rejectIntent(i,q,abi.encodeWithSelector(W.ChallengeMismatch.selector));
        vm.chainId(originalChain);
        assertEq(this.currentTestChainId(),originalChain,"restored chain ID");
        assertEq(account.domainSeparator(),originalDomain);
        executeIntent(i,q);assertEq(token.balanceOf(BOB),1 ether);
        assertEq(registry.nonces(address(account)),2);
    }
    function replayVaultEpoch() internal {
        trackOperation(vault.nonce()+1);
        A.Intent memory i=intent(address(vault),abi.encodeCall(V.proposeWithdrawal,(CAROL,1 ether)));
        A.Assertion memory q=sign(i);
        uint256 previousEpoch=vault.withdrawalEpoch();
        vm.prank(BOB);vault.lock();
        assertEq(vault.withdrawalEpoch(),previousEpoch+1);assertTrue(vault.locked());
        // Test the stale policy epoch before the downstream Locked check.
        rejectIntent(i,q,abi.encodeWithSelector(P.EpochMismatch.selector));
        assertEq(vault.nonce(),0);assertEq(registry.nonces(address(account)),2);
        rejectSigned(address(vault),abi.encodeCall(V.proposeWithdrawal,(CAROL,1 ether)),
            downstreamError(abi.encodeWithSelector(V.Locked.selector)));
    }
    function replayCredentialEpoch() internal {
        A.Intent memory i=intent(address(limit),abi.encodeCall(L.pay,(CAROL,1 ether)));
        A.Assertion memory q=sign(i);
        bytes32 second=bytes32(uint256(2));
        trackCredential(address(account),second);
        uint256 previousEpoch=registry.accountKeyEpoch(address(account));
        // Explicit test-only simulation of account-authenticated registry management,
        // as in Gate 7B. No such production account management route is implemented.
        vm.prank(address(account));
        registry.registerCredential(second,
            0x7cf27b188d034f7e8a52380304b51ac3c08969e277f21b35a60b48fc47669978,
            0x07775510db8ed040293d9ac69f7430dbba7dade63ce982299e04b79d227873d1);
        assertEq(registry.accountKeyEpoch(address(account)),previousEpoch+1);
        assertEq(registry.activeCredentialCount(address(account)),2);
        assertTrue(registry.canAuthorizeAtEpoch(address(account),CREDENTIAL,previousEpoch+1));
        rejectIntent(i,q,abi.encodeWithSelector(P.EpochMismatch.selector));
        // Original credential remains active; new valid epoch supports fresh execution.
        i=intent(address(limit),abi.encodeCall(L.pay,(CAROL,1 ether)));q=sign(i);
        executeIntent(i,q);
        assertEq(registry.nonces(address(account)),3);assertEq(token.balanceOf(CAROL),1 ether);
    }
    // Read through an external call so the IR optimizer cannot rematerialize CHAINID
    // after a test-only vm.chainId change in the calling function.
    function currentTestChainId() external view returns(uint256){return block.chainid;}

    function test_CrossDomainReplayIsolation() public {
        fund(address(limit),LIMIT_GRANT,40 ether);
        uint256 executedProposal=governor.proposalCount();
        grant(VAULT_GRANT,address(vault),20 ether);
        trackGrant(LIMIT_GRANT);
        uint256 duplicate=prepare(address(treasury),
            abi.encodeCall(T.releaseGrant,(LIMIT_GRANT,RELAY,1 ether,PURPOSE)));
        replayNonceAndChain(executedProposal,duplicate);
        replayVaultEpoch();
        replayCredentialEpoch();
        assertEq(token.totalSupply(),100 ether);
        assertEq(token.balanceOf(address(treasury)),40 ether);
        assertEq(token.balanceOf(address(vault)),20 ether);
        assertEq(token.balanceOf(address(limit)),36 ether);
        assertEq(token.balanceOf(ALICE),2 ether);
        assertEq(token.balanceOf(BOB),1 ether);
        assertEq(token.balanceOf(CAROL),1 ether);
        assertEq(token.balanceOf(RELAY),0);
        assertEq(limit.spent(),4 ether);
        assertEq(registry.nonces(address(account)),3);
        assertTrue(vault.locked());
        assertFalse(governor.proposal(duplicate).executed);
        conserved();
    }

    // 7D-09: Expired reward custody returns to treasury independently of grant pause.
    function test_ExpiredRewardTreasuryRecirculation() public {
        fund(address(rewards),REWARD_GRANT,10 ether);
        trackProgram(PROGRAM);trackBeneficiary(PROGRAM,BOB);
        bytes32 root=keccak256(bytes.concat(keccak256(abi.encode(PROGRAM,BOB,4 ether))));
        uint64 expiry=uint64(block.timestamp+10 days);
        govern(address(rewards),abi.encodeCall(D.createProgram,(PROGRAM,root,10 ether,expiry)));
        assertEq(rewards.reserved(),10 ether);
        vm.prank(BOB);rewards.claim(PROGRAM,4 ether,new bytes32[](0));
        assertTrue(rewards.claimed(PROGRAM,BOB));
        assertEq(rewards.reserved(),6 ether);
        assertEq(token.balanceOf(address(rewards)),6 ether);
        assertEq(token.balanceOf(BOB),4 ether);
        assertEq(token.balanceOf(address(treasury)),90 ether);
        conserved();

        vm.prank(EMERGENCY);treasury.pauseGrants();
        assertTrue(treasury.grantsPaused());
        vm.warp(expiry);
        reject(RELAY,address(rewards),abi.encodeCall(D.closeExpired,(PROGRAM)),bytes(""));
        vm.warp(uint256(expiry)+1);
        trackEpoch(issuer.currentPeriod());
        vm.prank(RELAY);rewards.closeExpired(PROGRAM);
        (bytes32 finalRoot,uint256 remaining,uint64 finalExpiry,bool closed)=rewards.programs(PROGRAM);
        assertEq(finalRoot,root);assertEq(finalExpiry,expiry);
        assertTrue(closed);assertEq(remaining,0);
        assertTrue(rewards.claimed(PROGRAM,BOB));
        assertEq(rewards.reserved(),0);
        assertEq(token.balanceOf(address(rewards)),0);
        assertEq(token.balanceOf(address(treasury)),96 ether);
        assertEq(token.balanceOf(BOB),4 ether);
        assertTrue(treasury.grantsPaused());conserved();
        reject(RELAY,address(rewards),abi.encodeCall(D.closeExpired,(PROGRAM)),bytes(""));

        bytes32 recycled=keccak256("expired reward recirculation");trackGrant(recycled);
        bytes memory redistribution=abi.encodeCall(T.releaseGrant,(recycled,address(vault),6 ether,PURPOSE));
        reject(RELAY,address(treasury),redistribution,
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector,RELAY,treasury.GOVERNANCE_ROLE()));
        reject(EMERGENCY,address(treasury),abi.encodeCall(T.unpauseGrants,()),
            abi.encodeWithSelector(IAccessControl.AccessControlUnauthorizedAccount.selector,EMERGENCY,treasury.GOVERNANCE_ROLE()));
        uint256 proposalId=prepare(address(treasury),redistribution);
        reject(RELAY,address(governor),abi.encodeCall(G.execute,(proposalId)),bytes(""));
        assertFalse(governor.proposal(proposalId).executed);
        assertFalse(treasury.executedGrants(recycled));
        assertEq(token.balanceOf(address(treasury)),96 ether);
        govern(address(treasury),abi.encodeCall(T.unpauseGrants,()));
        assertFalse(treasury.grantsPaused());
        vm.prank(RELAY);governor.execute(proposalId);
        assertTrue(governor.proposal(proposalId).executed);
        assertTrue(treasury.executedGrants(recycled));
        assertEq(token.balanceOf(address(treasury)),90 ether);
        assertEq(token.balanceOf(address(vault)),6 ether);
        assertEq(token.balanceOf(BOB),4 ether);
        assertEq(token.balanceOf(address(rewards)),0);
        assertEq(rewards.reserved(),0);
        assertEq(token.totalSupply(),100 ether);
        conserved();
    }

    // 7D-10: Test-only normal lifecycle across the shared-token domains.
    function testFuzz_IntegratedLifecycle(
        uint256 spendSeed,
        uint256 withdrawalSeed,
        uint256 rewardSeed,
        uint256 cooldownSeed
    ) public {
        uint256 spend=bound(spendSeed,1,5 ether);
        uint256 withdrawal=bound(withdrawalSeed,1,30 ether);
        uint256 reward=bound(rewardSeed,1,9 ether);
        uint256 cooldown=bound(cooldownSeed,1 days,2 days);
        bytes32 baseline=snapshot();

        fund(address(vault),VAULT_GRANT,30 ether);
        grant(LIMIT_GRANT,address(limit),40 ether);
        grant(REWARD_GRANT,address(rewards),10 ether);
        assertEq(token.balanceOf(address(treasury)),20 ether);
        assertEq(token.totalSupply(),100 ether);
        assertTrue(baseline!=snapshot());
        conserved();

        SpendingSnapshot memory initial=spendingSnapshot();
        signedCall(address(limit),abi.encodeCall(L.pay,(ALICE,spend)));
        signedCall(address(limit),abi.encodeCall(L.pay,(CAROL,spend)));
        SpendingSnapshot memory within=spendingSnapshot();
        assertEq(within.spent,2*spend);
        assertEq(within.lastPayment,vm.getBlockTimestamp());
        assertEq(within.balance,initial.balance-2*spend);
        assertFalse(within.locked);
        assertEq(token.balanceOf(ALICE),spend);
        assertEq(token.balanceOf(CAROL),spend);
        conserved();

        vm.warp(within.lastPayment+cooldown);
        signedCall(address(limit),abi.encodeCall(L.pay,(ALICE,spend)));
        SpendingSnapshot memory afterCooldown=spendingSnapshot();
        assertEq(afterCooldown.spent,spend);
        assertEq(afterCooldown.lastPayment,vm.getBlockTimestamp());
        assertEq(afterCooldown.balance,40 ether-3*spend);
        assertEq(token.balanceOf(ALICE),2*spend);
        conserved();

        uint256 operationId=approvedWithdrawal(BOB,withdrawal);
        vm.warp(vm.getBlockTimestamp()+vault.WITHDRAWAL_DELAY());
        vm.prank(RELAY);vault.execute(operationId);
        assertTrue(readOperation(operationId).executed);
        assertEq(token.balanceOf(BOB),withdrawal);
        assertEq(token.balanceOf(address(vault)),30 ether-withdrawal);
        conserved();

        trackProgram(PROGRAM);
        trackBeneficiary(PROGRAM,BOB);
        bytes32 root=keccak256(bytes.concat(keccak256(abi.encode(PROGRAM,BOB,reward))));
        uint64 expiry=uint64(vm.getBlockTimestamp()+10 days);
        uint256 creationId=govern(address(rewards),abi.encodeCall(D.createProgram,(PROGRAM,root,10 ether,expiry)));
        assertTrue(governor.proposal(creationId).executed);
        assertEq(rewards.reserved(),10 ether);
        vm.prank(BOB);rewards.claim(PROGRAM,reward,new bytes32[](0));
        assertTrue(rewards.claimed(PROGRAM,BOB));
        uint256 unused=10 ether-reward;
        assertEq(rewards.reserved(),unused);
        assertEq(token.balanceOf(address(rewards)),unused);
        assertEq(token.balanceOf(BOB),withdrawal+reward);
        conserved();

        vm.warp(uint256(expiry)+1);
        trackEpoch(issuer.currentPeriod());
        vm.prank(RELAY);rewards.closeExpired(PROGRAM);
        (bytes32 finalRoot,uint256 remaining,uint64 finalExpiry,bool closed)=rewards.programs(PROGRAM);
        assertEq(finalRoot,root);
        assertEq(finalExpiry,expiry);
        assertTrue(closed);
        assertEq(remaining,0);
        assertEq(rewards.reserved(),0);
        assertEq(token.balanceOf(address(rewards)),0);
        assertEq(token.balanceOf(address(treasury)),20 ether+unused);
        conserved();

        bytes32 recycled=keccak256("7D-10 normal reward recirculation");
        grant(recycled,address(vault),unused);
        assertEq(token.balanceOf(address(treasury)),20 ether);
        assertEq(token.balanceOf(address(vault)),30 ether-withdrawal+unused);
        assertEq(token.balanceOf(address(limit)),40 ether-3*spend);
        assertEq(token.balanceOf(ALICE),2*spend);
        assertEq(token.balanceOf(CAROL),spend);
        assertEq(token.balanceOf(BOB),withdrawal+reward);
        assertEq(token.totalSupply(),100 ether);
        assertEq(registry.nonces(address(account)),5);
        conserved();
    }
}

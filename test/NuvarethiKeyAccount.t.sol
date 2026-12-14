// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiKeyAccount as A} from "../src/nuvarethikey/NuvarethiKeyAccount.sol";
import {NuvarethiKeyRegistry as R} from "../src/nuvarethikey/NuvarethiKeyRegistry.sol";
import {NuvarethiKeyPolicy as P} from "../src/nuvarethikey/NuvarethiKeyPolicy.sol";
import {NuvarethiKeyVerifier as W} from "../src/nuvarethikey/NuvarethiKeyVerifier.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {NuvarethiLimit as L} from "../src/NuvarethiLimit.sol";
import {NuvarethiVaultV3 as V} from "../src/NuvarethiVaultV3.sol";
import {Base64} from "../lib/nuvarethikey-crypto/contracts/utils/Base64.sol";
contract NuvarethiKeyAccountTest is Test {
 R r; P p; A a; L l; V v; NuvarethiToken t;
 A.Enrollment e;
 address constant INIT=address(0x1001); address constant B=address(0x2002); address constant C=address(0x3003);
 bytes32 constant ID=bytes32(uint256(1));
 uint256 constant N=0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551;
 function setUp() public {deploy(true);}
 function deploy(bool authorized) internal {
  r=new R();t=new NuvarethiToken(1000 ether,address(this));t.sealIssuer(address(this));
  address predicted=vm.computeCreateAddress(address(this),vm.getNonce(address(this))+3);
  l=new L(t,authorized?predicted:INIT,5 ether,10 ether);
  v=new V(t,[authorized?predicted:INIT,B,C]);p=new P(l,v,r);
  e=A.Enrollment(INIT,ID,0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296,0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5,1,block.timestamp+10 days);
  a=new A(r,p,"nuvarethi.example","https://nuvarethi.example",keccak256(abi.encode(e)),predicted);
  assertEq(address(a),predicted);t.mint(address(l),100 ether);t.mint(address(v),100 ether);
 }
 function proof(bytes32 challenge) internal returns(A.Assertion memory q){
  q.authenticatorData=abi.encodePacked(sha256("nuvarethi.example"),bytes1(0x05),uint32(1));
  q.clientDataJSON=string.concat('{"type":"webauthn.get","challenge":"',Base64.encodeURL(abi.encodePacked(challenge)),'","origin":"https://nuvarethi.example","crossOrigin":false}');
  (bytes32 rr,bytes32 ss)=vm.signP256(1,sha256(abi.encodePacked(q.authenticatorData,sha256(bytes(q.clientDataJSON)))));
  q.r=uint256(rr);q.s=uint256(ss);
  if(q.s>N/2)q.s=N-q.s;
 }
 function enroll() internal {A.Assertion memory q=proof(a.enrollmentChallenge());vm.prank(INIT);a.enrollInitialCredential(e,q);assertTrue(a.initialized());assertEq(r.activeCredentialCount(address(a)),1);}
 function intent(address target,bytes memory data,bool rotation) internal view returns(A.Intent memory i){
  i=A.Intent(address(a),ID,target,data,r.nonces(address(a)),block.timestamp+1 days,P.IntentEpochs(r.accountKeyEpoch(address(a)),target==address(l)?0:v.generation(),target==address(l)||rotation?0:v.withdrawalEpoch()));
 }
 function pay(uint256 amount) internal view returns(A.Intent memory){return intent(address(l),abi.encodeCall(L.pay,(B,amount)),false);}
 function signed(A.Intent memory i) internal returns(A.Assertion memory){(,bytes32 h)=p.classifyAndHash(address(a),i.target,i.data,i.epochs);return proof(a.hashIntent(i,h));}
 function nonce() internal view returns(uint256){return r.nonces(address(a));}
 function test_Enrollment() public {enroll();assertEq(r.accountKeyEpoch(address(a)),1);}
 function test_UnauthorizedEnrollment() public {A.Assertion memory q=proof(a.enrollmentChallenge());vm.expectRevert(A.UnauthorizedInitializer.selector);a.enrollInitialCredential(e,q);assertFalse(a.initialized());}
 function test_CommitmentMismatch() public {A.Assertion memory q=proof(a.enrollmentChallenge());e.salt++;vm.prank(INIT);vm.expectRevert(A.EnrollmentCommitmentMismatch.selector);a.enrollInitialCredential(e,q);assertFalse(a.initialized());}
 function test_DuplicateEnrollment() public {enroll();A.Assertion memory q=proof(a.enrollmentChallenge());vm.prank(INIT);vm.expectRevert(A.AlreadyInitialized.selector);a.enrollInitialCredential(e,q);}
 function test_UninitializedExecution() public {A.Intent memory i=pay(1);A.Assertion memory q;vm.expectRevert(A.NotInitialized.selector);a.executeWithPasskey(i,q);}
 function test_EnrollmentWindow() public {A.Assertion memory q=proof(a.enrollmentChallenge());vm.warp(a.enrollmentDeadline()+1);vm.prank(INIT);vm.expectRevert(A.Expired.selector);a.enrollInitialCredential(e,q);assertFalse(a.initialized());}
 function test_InvalidEnrollmentSignature() public {A.Assertion memory q=proof(a.enrollmentChallenge());q.r=0;vm.prank(INIT);vm.expectRevert(W.InvalidP256Signature.selector);a.enrollInitialCredential(e,q);assertFalse(a.initialized());}
 function test_Payment() public {enroll();A.Intent memory i=pay(2 ether);A.Assertion memory q=signed(i);a.executeWithPasskey(i,q);assertEq(t.balanceOf(B),2 ether);assertEq(l.spent(),2 ether);assertEq(nonce(),1);}
 function test_WithdrawalProposal() public {enroll();A.Intent memory i=intent(address(v),abi.encodeCall(V.proposeWithdrawal,(B,1 ether)),false);A.Assertion memory q=signed(i);bytes memory out=a.executeWithPasskey(i,q);assertEq(abi.decode(out,(uint256)),1);assertEq(v.nonce(),1);assertEq(nonce(),1);assertEq(t.balanceOf(B),0);}
 function test_NativeOwnerRejection() public {deploy(false);enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);vm.expectRevert(abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,bytes("")));a.executeWithPasskey(i,q);assertEq(nonce(),0);assertEq(t.balanceOf(B),0);}
 function test_NativeSignerRejection() public {deploy(false);enroll();A.Intent memory i=intent(address(v),abi.encodeCall(V.proposeWithdrawal,(B,1)),false);A.Assertion memory q=signed(i);vm.expectRevert(abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,abi.encodeWithSelector(V.NotSigner.selector)));a.executeWithPasskey(i,q);assertEq(nonce(),0);assertEq(v.nonce(),0);}
 function test_SpendingCapRollback() public {enroll();A.Intent memory i=pay(6 ether);A.Assertion memory q=signed(i);vm.expectRevert(abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,bytes("")));a.executeWithPasskey(i,q);assertEq(nonce(),0);assertEq(l.spent(),0);assertEq(t.balanceOf(address(l)),100 ether);assertEq(t.balanceOf(B),0);}
 function test_VaultLockRollback() public {enroll();vm.prank(B);v.lock();A.Intent memory i=intent(address(v),abi.encodeCall(V.proposeWithdrawal,(B,1)),false);A.Assertion memory q=signed(i);vm.expectRevert(abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,abi.encodeWithSelector(V.Locked.selector)));a.executeWithPasskey(i,q);assertEq(nonce(),0);assertEq(v.nonce(),0);}
 function test_Replay() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);a.executeWithPasskey(i,q);vm.expectRevert(A.InvalidNonce.selector);a.executeWithPasskey(i,q);assertEq(nonce(),1);assertEq(t.balanceOf(B),1);}
 function test_AmountMutation() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);i.data=abi.encodeCall(L.pay,(B,2));vm.expectRevert(W.ChallengeMismatch.selector);a.executeWithPasskey(i,q);assertEq(nonce(),0);}
 function test_RecipientMutation() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);i.data=abi.encodeCall(L.pay,(C,1));vm.expectRevert(W.ChallengeMismatch.selector);a.executeWithPasskey(i,q);assertEq(nonce(),0);}
 function test_WrongAccount() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);i.account=C;vm.expectRevert(A.InvalidAccount.selector);a.executeWithPasskey(i,q);}
 function test_WrongChain() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);vm.chainId(block.chainid+1);vm.expectRevert(W.ChallengeMismatch.selector);a.executeWithPasskey(i,q);assertEq(nonce(),0);}
 function test_ExpiredIntent() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);vm.warp(i.deadline+1);vm.expectRevert(A.Expired.selector);a.executeWithPasskey(i,q);}
 function test_RotationDuringLock() public {enroll();vm.prank(B);v.lock();A.Intent memory i=intent(address(v),abi.encodeCall(V.proposeRotation,(C,INIT)),true);A.Assertion memory q=signed(i);a.executeWithPasskey(i,q);assertEq(v.nonce(),1);assertTrue(v.locked());assertEq(nonce(),1);}

 function fresh(bytes32 commitment) internal returns(A){address predicted=vm.computeCreateAddress(address(this),vm.getNonce(address(this)));return new A(r,p,"nuvarethi.example","https://nuvarethi.example",commitment,predicted);}
 function test_EnrollmentExactWindow() public {vm.warp(a.enrollmentDeadline());enroll();assertEq(nonce(),0);}
 function test_EnrollmentOwnExpiry() public {e.expiry=block.timestamp+1;a=fresh(keccak256(abi.encode(e)));A.Assertion memory q=proof(a.enrollmentChallenge());vm.warp(e.expiry+1);vm.prank(INIT);vm.expectRevert(A.Expired.selector);a.enrollInitialCredential(e,q);assertFalse(a.initialized());}
 function test_ZeroCommitment() public {address predicted=vm.computeCreateAddress(address(this),vm.getNonce(address(this)));vm.expectRevert(A.InvalidConfiguration.selector);new A(r,p,"nuvarethi.example","https://nuvarethi.example",0,predicted);}
 function test_RegistryMismatch() public {R other=new R();address predicted=vm.computeCreateAddress(address(this),vm.getNonce(address(this)));vm.expectRevert(A.InvalidConfiguration.selector);new A(other,p,"nuvarethi.example","https://nuvarethi.example",bytes32(uint256(1)),predicted);}
 function test_PredictionMismatch() public {vm.expectRevert(A.InvalidConfiguration.selector);new A(r,p,"nuvarethi.example","https://nuvarethi.example",bytes32(uint256(1)),B);}
 function test_ZeroDependency() public {address predicted=vm.computeCreateAddress(address(this),vm.getNonce(address(this)));vm.expectRevert(A.InvalidConfiguration.selector);new A(R(address(0)),p,"nuvarethi.example","https://nuvarethi.example",bytes32(uint256(1)),predicted);}
 // Impersonation deliberately simulates a future authenticated credential-management path.
 function test_StaleKeyEpochSimulated() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);vm.prank(address(a));r.registerCredential(bytes32(uint256(2)),e.qx,0xb01cbd1c01e58065711814b583f061e9d431cca994cea1313449bf97c840ae0a);vm.expectRevert(P.EpochMismatch.selector);a.executeWithPasskey(i,q);assertEq(nonce(),0);}
 function test_StaleWithdrawalEpoch() public {enroll();A.Intent memory i=intent(address(v),abi.encodeCall(V.proposeWithdrawal,(B,1)),false);A.Assertion memory q=signed(i);vm.prank(B);v.lock();vm.expectRevert(P.EpochMismatch.selector);a.executeWithPasskey(i,q);assertEq(nonce(),0);}
 function test_UnusedEpoch() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);i.epochs.vaultGeneration=1;vm.expectRevert(P.EpochMismatch.selector);a.executeWithPasskey(i,q);assertEq(nonce(),0);}
 function test_UnknownCredential() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);i.credentialId=bytes32(uint256(99));vm.expectRevert(A.CredentialUnavailable.selector);a.executeWithPasskey(i,q);assertEq(nonce(),0);}
 function test_FutureNonce() public {enroll();A.Intent memory i=pay(1);i.nonce=1;A.Assertion memory q=signed(i);vm.expectRevert(A.InvalidNonce.selector);a.executeWithPasskey(i,q);assertEq(nonce(),0);}
 function test_SequentialNonces() public {enroll();for(uint256 j;j<3;j++){A.Intent memory i=pay(1);A.Assertion memory q=signed(i);a.executeWithPasskey(i,q);assertEq(nonce(),j+1);}assertEq(t.balanceOf(B),3);}
 function test_OldNonceAfterTwoPayments() public {enroll();A.Intent memory old=pay(1);A.Assertion memory q=signed(old);a.executeWithPasskey(old,q);A.Intent memory i=pay(2);A.Assertion memory q2=signed(i);a.executeWithPasskey(i,q2);vm.expectRevert(A.InvalidNonce.selector);a.executeWithPasskey(old,q);assertEq(nonce(),2);}
 function test_CrossAccountDomain() public {enroll();A first=a;A.Intent memory i=pay(1);A.Assertion memory q=signed(i);a=fresh(keccak256(abi.encode(e)));enroll();i.account=address(a);vm.expectRevert(W.ChallengeMismatch.selector);a.executeWithPasskey(i,q);assertEq(r.nonces(address(first)),0);assertEq(nonce(),0);}
 function test_CrossAccountEnrollmentProof() public {A.Assertion memory q=proof(a.enrollmentChallenge());A first=a;a=fresh(keccak256(abi.encode(e)));vm.prank(INIT);vm.expectRevert(W.ChallengeMismatch.selector);a.enrollInitialCredential(e,q);assertFalse(a.initialized());assertFalse(first.initialized());}
 function test_SignedSpendingLockUnlock() public {enroll();A.Intent memory i=intent(address(l),abi.encodeCall(L.setLocked,(true)),false);A.Assertion memory q=signed(i);a.executeWithPasskey(i,q);assertTrue(l.locked());i=intent(address(l),abi.encodeCall(L.setLocked,(false)),false);q=signed(i);a.executeWithPasskey(i,q);assertFalse(l.locked());assertEq(nonce(),2);}
 function test_SignedVaultApproval() public {enroll();vm.prank(B);uint256 id=v.proposeWithdrawal(C,1);A.Intent memory i=intent(address(v),abi.encodeCall(V.approve,(id)),false);A.Assertion memory q=signed(i);a.executeWithPasskey(i,q);assertTrue(v.approved(id,address(a)));assertEq(nonce(),1);}
 function test_DuplicateVaultVoteRollback() public {enroll();vm.prank(B);uint256 id=v.proposeWithdrawal(C,1);A.Intent memory i=intent(address(v),abi.encodeCall(V.approve,(id)),false);A.Assertion memory q=signed(i);a.executeWithPasskey(i,q);i=intent(address(v),abi.encodeCall(V.approve,(id)),false);q=signed(i);vm.expectRevert(abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,abi.encodeWithSelector(V.DuplicateVote.selector)));a.executeWithPasskey(i,q);assertEq(nonce(),1);assertTrue(v.approved(id,address(a)));}
 function test_ExactIntentDeadline() public {enroll();A.Intent memory i=pay(1);A.Assertion memory q=signed(i);vm.warp(i.deadline);a.executeWithPasskey(i,q);assertEq(nonce(),1);}
 function test_CumulativeCapRollback() public {enroll();for(uint256 j;j<2;j++){A.Intent memory i=pay(5 ether);A.Assertion memory q=signed(i);a.executeWithPasskey(i,q);}A.Intent memory bad=pay(1);A.Assertion memory qb=signed(bad);vm.expectRevert(abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,bytes("")));a.executeWithPasskey(bad,qb);assertEq(nonce(),2);assertEq(l.spent(),10 ether);assertEq(t.balanceOf(B),10 ether);}
}

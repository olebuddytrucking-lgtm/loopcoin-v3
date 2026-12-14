// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {LoopKeyAccount as A} from "../src/loopkey/LoopKeyAccount.sol";
import {LoopKeyRegistry as R} from "../src/loopkey/LoopKeyRegistry.sol";
import {LoopKeyPolicy as P} from "../src/loopkey/LoopKeyPolicy.sol";
import {LoopKeyVerifier as W} from "../src/loopkey/LoopKeyVerifier.sol";
import {LoopToken} from "../src/LoopToken.sol";
import {LoopLimit as L} from "../src/LoopLimit.sol";
import {LoopVaultV3 as V} from "../src/LoopVaultV3.sol";
import {Base64} from "../lib/loopkey-crypto/contracts/utils/Base64.sol";
contract AccountModelHandler is Test {
 R public registry; LoopToken public token;
 A[2] public accounts; L[2] public limits; V[2] public vaults; P[2] public policies;
 struct Model {uint256 nonce;uint256 balance;uint256 spent;uint256 last;bool locked;bool vaultLocked;uint256 epoch;uint256 proposals;uint256 generation;address secondary;}
 Model[2] private m;
 uint256 public rotationCycles;uint256 public quorumCycles;uint256 public staleEpochRejections;uint256 public validExecutions;uint256 public rejectedAttempts;uint256 public clock;uint256 public received;
 address constant RECIPIENT=address(0x12345);address constant B=address(0x2222);address constant C=address(0x3333);
 uint256 constant N=0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551;
 bytes32 constant ID=bytes32(uint256(1));
 A.Intent[2] private previous; A.Assertion[2] private previousProof;
 constructor(){registry=new R();token=new LoopToken(1000 ether,address(this));}
 function initialize() external {
  require(address(accounts[0])==address(0));token.sealIssuer(address(this));clock=vm.getBlockTimestamp();
  for(uint256 j;j<2;j++){
   address predicted=vm.computeCreateAddress(address(this),vm.getNonce(address(this))+3);
   limits[j]=new L(token,predicted,5 ether,10 ether);
   vaults[j]=new V(token,[predicted,B,C]);policies[j]=new P(limits[j],vaults[j],registry);
   A.Enrollment memory e=A.Enrollment(address(this),ID,0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296,0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5,j,clock+1 days);
   accounts[j]=new A(registry,policies[j],"loopcoin.example","https://loopcoin.example",keccak256(abi.encode(e)),predicted);
   accounts[j].enrollInitialCredential(e,proof(accounts[j].enrollmentChallenge()));
   token.mint(address(limits[j]),100 ether);token.mint(address(vaults[j]),100 ether);m[j].balance=100 ether;m[j].generation=1;m[j].secondary=C;
  }
  payment(0,0);payment(1,0);mutate(0);mutate(1);staleEpoch(0);quorumCycle(0);rotationCycle(0);
 }
 function proof(bytes32 challenge) private returns(A.Assertion memory q){
  q.authenticatorData=abi.encodePacked(sha256("loopcoin.example"),bytes1(0x05),uint32(1));
  q.clientDataJSON=string.concat('{"type":"webauthn.get","challenge":"',Base64.encodeURL(abi.encodePacked(challenge)),'","origin":"https://loopcoin.example"}');
  (bytes32 rr,bytes32 ss)=vm.signP256(1,sha256(abi.encodePacked(q.authenticatorData,sha256(bytes(q.clientDataJSON)))));
  q.r=uint256(rr);q.s=uint256(ss);if(q.s>N/2)q.s=N-q.s;
 }
 function make(uint256 j,bool vault,bytes memory data) private view returns(A.Intent memory i){
  i=A.Intent(address(accounts[j]),ID,vault?address(vaults[j]):address(limits[j]),data,m[j].nonce,clock+1 days,P.IntentEpochs(1,vault?m[j].generation:0,vault?m[j].epoch:0));
 }
 function sign(uint256 j,A.Intent memory i) private returns(A.Assertion memory){
  (,bytes32 h)=policies[j].classifyAndHash(address(accounts[j]),i.target,i.data,i.epochs);
  return proof(accounts[j].hashIntent(i,h));
 }
 function success(uint256 j,A.Intent memory i,A.Assertion memory q) private {
  accounts[j].executeWithPasskey(i,q);m[j].nonce++;validExecutions++;previous[j]=i;previousProof[j]=q;
 }
 function reject(uint256 j,A.Intent memory i,A.Assertion memory q,bytes memory reason) private {
  (bool ok,bytes memory out)=address(accounts[j]).call(abi.encodeCall(A.executeWithPasskey,(i,q)));
  assertFalse(ok);assertEq(out,reason);rejectedAttempts++;
 }
 function payment(uint256 seed,uint256 raw) public {
  uint256 j=seed%2;uint256 amount=1+raw%(6 ether);
  A.Intent memory i=make(j,false,abi.encodeCall(L.pay,(RECIPIENT,amount)));A.Assertion memory q=sign(j,i);
  uint256 spent=clock>=m[j].last+1 days?0:m[j].spent;
  if(!m[j].locked&&amount<=5 ether&&amount<=10 ether-spent&&amount<=m[j].balance){
   success(j,i,q);m[j].spent=spent+amount;m[j].last=clock;m[j].balance-=amount;received+=amount;
  }else{
   bytes memory reason;
   if(!m[j].locked&&amount<=5 ether&&amount<=10 ether-spent&&amount>m[j].balance)
    reason=abi.encodeWithSignature("ERC20InsufficientBalance(address,uint256,uint256)",address(limits[j]),m[j].balance,amount);
   reject(j,i,q,abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,reason));
  }assertModel();
 }
 function spendingLock(uint256 seed,bool value) external {
  uint256 j=seed%2;A.Intent memory i=make(j,false,abi.encodeCall(L.setLocked,(value)));success(j,i,sign(j,i));m[j].locked=value;assertModel();
 }
 function mutate(uint256 seed) public {
  uint256 j=seed%2;A.Intent memory i=make(j,false,abi.encodeCall(L.pay,(RECIPIENT,1)));A.Assertion memory q=sign(j,i);
  i.data=abi.encodeCall(L.pay,(RECIPIENT,2));reject(j,i,q,abi.encodeWithSelector(W.ChallengeMismatch.selector));assertModel();
 }
 function replay(uint256 seed) external {
  uint256 j=seed%2;A.Intent memory i=previous[j];A.Assertion memory q=previousProof[j];
  reject(j,i,q,abi.encodeWithSelector(clock>i.deadline?A.Expired.selector:A.InvalidNonce.selector));assertModel();
 }
 function advance(uint256 raw) external {clock+=1+raw%(3 days);vm.warp(clock);assertModel();}
 function vaultAction(uint256 seed,bool lockAction) external {
  uint256 j=seed%2;A.Intent memory i=make(j,true,lockAction?abi.encodeCall(V.lock,()):abi.encodeCall(V.proposeWithdrawal,(RECIPIENT,1)));A.Assertion memory q=sign(j,i);
  if(m[j].vaultLocked)reject(j,i,q,abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,abi.encodeWithSelector(V.Locked.selector)));
  else {success(j,i,q);if(lockAction){m[j].vaultLocked=true;m[j].epoch++;}else m[j].proposals++;}assertModel();
 }
 function staleEpoch(uint256 seed) public {
  uint256 j=seed%2;
  // Restore an unlocked vault via the native two-signer delayed unlock path.
  if(m[j].vaultLocked){
   vm.prank(B);uint256 id=vaults[j].proposeUnlock();m[j].proposals++;
   vm.prank(B);vaults[j].approve(id);vm.prank(m[j].secondary);vaults[j].approve(id);
   clock+=2 days;vm.warp(clock);vaults[j].execute(id);
   m[j].vaultLocked=false;m[j].epoch++;assertModel();
  }
  A.Intent memory i=make(j,true,abi.encodeCall(V.proposeWithdrawal,(RECIPIENT,1)));
  A.Assertion memory q=sign(j,i);
  // Prove the original assertion is valid before changing only the vault epoch.
  (,bytes32 h)=policies[j].classifyAndHash(address(accounts[j]),i.target,i.data,i.epochs);
  (,,uint256 x,uint256 y)=registry.getCredential(address(accounts[j]),ID);
  assertTrue(accounts[j].verifier().verifyAssertion(accounts[j].hashIntent(i,h),q.authenticatorData,q.clientDataJSON,x,y,q.r,q.s));
  vm.prank(B);vaults[j].lock();m[j].vaultLocked=true;m[j].epoch++;
  assertEq(i.nonce,registry.nonces(address(accounts[j])));assertLe(clock,i.deadline);
  reject(j,i,q,abi.encodeWithSelector(P.EpochMismatch.selector));staleEpochRejections++;assertModel();
  // A freshly signed unlock proposal at the new epoch must succeed.
  A.Intent memory fresh=make(j,true,abi.encodeCall(V.proposeUnlock,()));
  success(j,fresh,sign(j,fresh));m[j].proposals++;assertModel();
 }

 function checkQuorum(uint256 j,uint256 id,uint8 votes,uint8 cancels,uint256 ready,bool canceled) private view {
  (V.Kind kind,address target,address replacement,uint256 amount,uint256 gen,uint256 epoch,,uint256 actualReady,uint8 av,uint8 cv,bool closed,bool executed)=vaults[j].operations(id);
  assertEq(uint8(kind),uint8(V.Kind.Withdrawal));assertEq(target,RECIPIENT);assertEq(replacement,address(0));assertEq(amount,1);
  assertEq(gen,m[j].generation);assertEq(epoch,m[j].epoch);assertEq(actualReady,ready);assertEq(av,votes);assertEq(cv,cancels);assertEq(closed,canceled);assertFalse(executed);
  assertEq(vaults[j].approved(id,address(accounts[j])),votes>=1);assertEq(vaults[j].approved(id,B),votes>=2);
  assertEq(vaults[j].cancelApproved(id,address(accounts[j])),cancels>=1);assertEq(vaults[j].cancelApproved(id,B),cancels>=2);assertModel();
 }
 function nativeReject(uint256 j,uint256 id,bytes4 err) private {
  (bool ok,bytes memory out)=address(vaults[j]).call(abi.encodeCall(V.execute,(id)));
  assertFalse(ok);assertEq(out,abi.encodeWithSelector(err));assertModel();
 }
 function quorumCycle(uint256 seed) public {
  uint256 j=seed%2;
  if(m[j].vaultLocked){
   vm.prank(B);uint256 unlockId=vaults[j].proposeUnlock();m[j].proposals++;
   vm.prank(B);vaults[j].approve(unlockId);vm.prank(m[j].secondary);vaults[j].approve(unlockId);
   clock+=2 days;vm.warp(clock);vaults[j].execute(unlockId);m[j].vaultLocked=false;m[j].epoch++;
  }
  A.Intent memory i=make(j,true,abi.encodeCall(V.proposeWithdrawal,(RECIPIENT,1)));
  success(j,i,sign(j,i));uint256 id=++m[j].proposals;checkQuorum(j,id,0,0,0,false);
  i=make(j,true,abi.encodeCall(V.approve,(id)));success(j,i,sign(j,i));checkQuorum(j,id,1,0,0,false);
  nativeReject(j,id,V.NoQuorum.selector);
  i=make(j,true,abi.encodeCall(V.approve,(id)));reject(j,i,sign(j,i),abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,abi.encodeWithSelector(V.DuplicateVote.selector)));checkQuorum(j,id,1,0,0,false);
  vm.prank(B);vaults[j].approve(id);uint256 ready=clock+2 days;checkQuorum(j,id,2,0,ready,false);
  nativeReject(j,id,V.TooEarly.selector);
  i=make(j,true,abi.encodeCall(V.voteCancel,(id)));success(j,i,sign(j,i));checkQuorum(j,id,2,1,ready,false);
  i=make(j,true,abi.encodeCall(V.voteCancel,(id)));reject(j,i,sign(j,i),abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,abi.encodeWithSelector(V.DuplicateVote.selector)));checkQuorum(j,id,2,1,ready,false);
  vm.prank(B);vaults[j].voteCancel(id);checkQuorum(j,id,2,2,ready,true);
  clock=ready;vm.warp(clock);nativeReject(j,id,V.Closed.selector);checkQuorum(j,id,2,2,ready,true);
  i=make(j,true,abi.encodeCall(V.proposeWithdrawal,(RECIPIENT,1)));success(j,i,sign(j,i));uint256 fresh=++m[j].proposals;checkQuorum(j,fresh,0,0,0,false);
  quorumCycles++;
 }
 function rotationIntent(uint256 j,bytes memory data) private view returns(A.Intent memory i){
  i=make(j,true,data);i.epochs.withdrawalEpoch=0;
 }
 function rotationCycle(uint256 seed) public {
  uint256 j=seed%2;
  if(!m[j].vaultLocked){vm.prank(B);vaults[j].lock();m[j].vaultLocked=true;m[j].epoch++;}
  address old=m[j].secondary;address next=old==C?address(0x4444):C;
  A.Intent memory i=rotationIntent(j,abi.encodeCall(V.proposeRotation,(old,next)));
  success(j,i,sign(j,i));uint256 id=++m[j].proposals;assertModel();
  i=rotationIntent(j,abi.encodeCall(V.approve,(id)));success(j,i,sign(j,i));
  nativeReject(j,id,V.NoQuorum.selector);
  i=rotationIntent(j,abi.encodeCall(V.approve,(id)));
  reject(j,i,sign(j,i),abi.encodeWithSelector(A.DownstreamExecutionFailed.selector,abi.encodeWithSelector(V.DuplicateVote.selector)));assertModel();
  vm.prank(B);vaults[j].approve(id);
  (,,,,,,,uint256 ready,uint8 votes,,,)=vaults[j].operations(id);
  assertEq(votes,2);assertEq(ready,clock+14 days);
  i=rotationIntent(j,abi.encodeCall(V.proposeRotation,(old,next)));i.deadline=ready+1 days;
  A.Assertion memory q=sign(j,i);
  clock=ready-1;vm.warp(clock);nativeReject(j,id,V.TooEarly.selector);
  clock=ready;vm.warp(clock);vaults[j].execute(id);
  m[j].generation++;m[j].secondary=next;
  assertFalse(vaults[j].isSigner(old));assertTrue(vaults[j].isSigner(next));assertModel();
  assertEq(i.nonce,registry.nonces(address(accounts[j])));assertLe(clock,i.deadline);
  reject(j,i,q,abi.encodeWithSelector(P.EpochMismatch.selector));assertModel();
  i=rotationIntent(j,abi.encodeCall(V.proposeRotation,(next,old)));
  success(j,i,sign(j,i));m[j].proposals++;rotationCycles++;assertModel();
 }
 function crossAccount(uint256 seed) external {
  uint256 j=seed%2;A.Intent memory i=make(j,false,abi.encodeCall(L.pay,(RECIPIENT,1)));A.Assertion memory q=sign(j,i);
  reject(1-j,i,q,abi.encodeWithSelector(A.InvalidAccount.selector));assertModel();
 }
 function duplicateEnroll(uint256 seed) external {
  uint256 j=seed%2;A.Enrollment memory e;A.Assertion memory q;
  (bool ok,bytes memory out)=address(accounts[j]).call(abi.encodeCall(A.enrollInitialCredential,(e,q)));
  assertFalse(ok);assertEq(out,abi.encodeWithSelector(A.AlreadyInitialized.selector));rejectedAttempts++;assertModel();
 }
 function assertModel() public view {
  assertEq(block.timestamp,clock);assertEq(token.balanceOf(RECIPIENT),received);assertEq(token.totalSupply(),400 ether);
  uint256 sum=received;
  for(uint256 j;j<2;j++){
   assertEq(registry.nonces(address(accounts[j])),m[j].nonce);assertEq(registry.accountKeyEpoch(address(accounts[j])),1);assertEq(registry.activeCredentialCount(address(accounts[j])),1);assertTrue(accounts[j].initialized());
   assertEq(token.balanceOf(address(limits[j])),m[j].balance);assertEq(limits[j].spent(),m[j].spent);assertEq(limits[j].lastPayment(),m[j].last);assertEq(limits[j].locked(),m[j].locked);assertEq(limits[j].owner(),address(accounts[j]));
   assertEq(vaults[j].locked(),m[j].vaultLocked);assertEq(vaults[j].withdrawalEpoch(),m[j].epoch);assertEq(vaults[j].generation(),m[j].generation);assertEq(vaults[j].nonce(),m[j].proposals);assertEq(vaults[j].signers(0),address(accounts[j]));assertEq(vaults[j].signers(1),B);assertEq(vaults[j].signers(2),m[j].secondary);assertEq(token.balanceOf(address(vaults[j])),100 ether);
   sum+=m[j].balance+100 ether;
  }assertEq(sum,400 ether);assertEq(validExecutions,m[0].nonce+m[1].nonce);
 }
}
contract LoopKeyAccountInvariantTest is StdInvariant,Test {
 AccountModelHandler h;
 function setUp() public {h=new AccountModelHandler();h.initialize();bytes4[] memory s=new bytes4[](11);s[0]=h.payment.selector;s[1]=h.spendingLock.selector;s[2]=h.mutate.selector;s[3]=h.replay.selector;s[4]=h.advance.selector;s[5]=h.vaultAction.selector;s[6]=h.crossAccount.selector;s[7]=h.duplicateEnroll.selector;s[8]=h.staleEpoch.selector;s[9]=h.quorumCycle.selector;s[10]=h.rotationCycle.selector;targetContract(address(h));targetSelector(FuzzSelector(address(h),s));}
 function invariant_AccountModel() public view {h.assertModel();assertGe(h.validExecutions(),2);assertGe(h.rejectedAttempts(),2);assertGe(h.staleEpochRejections(),1);assertGe(h.quorumCycles(),1);assertGe(h.rotationCycles(),1);}
}

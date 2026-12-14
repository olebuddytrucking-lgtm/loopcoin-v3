// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiKeyPolicy as P} from "../src/nuvarethikey/NuvarethiKeyPolicy.sol";
import {NuvarethiKeyRegistry as R} from "../src/nuvarethikey/NuvarethiKeyRegistry.sol";
import {NuvarethiVaultV3 as V} from "../src/NuvarethiVaultV3.sol";
import {NuvarethiLimit as L} from "../src/NuvarethiLimit.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
contract NuvarethiKeyPolicyTest is Test {
 P p; R r; V v; L l;
 address constant A=address(0xA); address constant B=address(0xB); address constant C=address(0xC); address constant D=address(0xD);
 function setUp() public {
  NuvarethiToken t=new NuvarethiToken(1000 ether,address(this));
  v=new V(t,[A,B,C]); l=new L(t,A,5 ether,10 ether);r=new R();p=new P(l,v,r);
  vm.prank(A);r.registerCredential(bytes32(uint256(1)),0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296,0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5);
 }
 function routine() internal view returns(P.IntentEpochs memory){return P.IntentEpochs(r.accountKeyEpoch(A),0,0);}
 function base() internal view returns(P.IntentEpochs memory){return P.IntentEpochs(r.accountKeyEpoch(A),v.generation(),v.withdrawalEpoch());}
 function rotation() internal view returns(P.IntentEpochs memory){return P.IntentEpochs(r.accountKeyEpoch(A),v.generation(),0);}
 function withdrawal() internal returns(uint256){vm.prank(A);return v.proposeWithdrawal(B,1);}
 function rotate() internal returns(uint256){vm.prank(A);return v.proposeRotation(B,D);}
 function unlock() internal returns(uint256){vm.prank(A);v.lock();vm.prank(A);return v.proposeUnlock();}
 function check(address t,bytes memory d,P.IntentEpochs memory e,P.ActionKind expected) internal view {
  (P.ActionKind a,bytes32 h)=p.classifyAndHash(A,t,d,e);assertEq(uint8(a),uint8(expected));
  assertEq(h,keccak256(abi.encode(p.ACTION_TYPEHASH(),uint8(expected),t,keccak256(d),e.accountKeyEpoch,e.vaultGeneration,e.withdrawalEpoch)));
 }
 function test_LimitPay() public {check(address(l),abi.encodeCall(L.pay,(B,1)),routine(),P.ActionKind.LimitPay);}
 function test_LimitLock() public {check(address(l),abi.encodeCall(L.setLocked,(true)),routine(),P.ActionKind.LimitLock);}
 function test_LimitUnlock() public {check(address(l),abi.encodeCall(L.setLocked,(false)),routine(),P.ActionKind.LimitUnlock);}
 function test_VaultProposeWithdrawal() public {check(address(v),abi.encodeCall(V.proposeWithdrawal,(B,1)),base(),P.ActionKind.VaultProposeWithdrawal);}
 function test_VaultApproveWithdrawal() public {check(address(v),abi.encodeCall(V.approve,(withdrawal())),base(),P.ActionKind.VaultApproveWithdrawal);}
 function test_VaultCancelWithdrawal() public {check(address(v),abi.encodeCall(V.voteCancel,(withdrawal())),base(),P.ActionKind.VaultCancelWithdrawal);}
 function test_VaultProposeRotation() public {check(address(v),abi.encodeCall(V.proposeRotation,(B,D)),rotation(),P.ActionKind.VaultProposeRotation);}
 function test_VaultApproveRotation() public {check(address(v),abi.encodeCall(V.approve,(rotate())),rotation(),P.ActionKind.VaultApproveRotation);}
 function test_VaultCancelRotation() public {check(address(v),abi.encodeCall(V.voteCancel,(rotate())),rotation(),P.ActionKind.VaultCancelRotation);}
 function test_VaultEmergencyLock() public {check(address(v),abi.encodeCall(V.lock,()),base(),P.ActionKind.VaultEmergencyLock);}
 function test_VaultProposeUnlock() public {vm.prank(A);v.lock();check(address(v),abi.encodeCall(V.proposeUnlock,()),base(),P.ActionKind.VaultProposeUnlock);}
 function test_VaultApproveUnlock() public {uint256 id=unlock();check(address(v),abi.encodeCall(V.approve,(id)),base(),P.ActionKind.VaultApproveUnlock);}
 function test_VaultCancelUnlock() public {uint256 id=unlock();check(address(v),abi.encodeCall(V.voteCancel,(id)),base(),P.ActionKind.VaultCancelUnlock);}
 function reject(address t,bytes memory d,P.IntentEpochs memory e,bytes4 err) internal {vm.expectRevert(err);p.classifyAndHash(A,t,d,e);}
 function test_InvalidTarget() public {reject(D,abi.encodeCall(L.pay,(B,1)),routine(),P.InvalidTarget.selector);}
 function test_UnsupportedSelector() public {P.IntentEpochs memory e=base();vm.expectRevert(abi.encodeWithSelector(P.UnsupportedSelector.selector,V.execute.selector));p.classifyAndHash(A,address(v),abi.encodeCall(V.execute,(1)),e);}
 function test_Truncated() public {reject(address(l),hex"12",routine(),P.EmptyCalldata.selector);}
 function test_DirtyAddress() public {reject(address(l),abi.encodePacked(L.pay.selector,bytes32(uint256(uint160(B))|(1<<255)),bytes32(uint256(1))),routine(),P.InvalidActionParameters.selector);}
 function test_DirtyBool() public {reject(address(l),abi.encodePacked(L.setLocked.selector,bytes32(uint256(2))),routine(),P.InvalidActionParameters.selector);}
 function test_ZeroAmount() public {reject(address(l),abi.encodeCall(L.pay,(B,0)),routine(),P.InvalidActionParameters.selector);}
 function test_Nonexistent() public {P.IntentEpochs memory e=base();vm.expectRevert(abi.encodeWithSelector(P.NonexistentOperation.selector,999));p.classifyAndHash(A,address(v),abi.encodeCall(V.approve,(999)),e);}
 function test_KeyEpoch() public {P.IntentEpochs memory e=routine();e.accountKeyEpoch++;reject(address(l),abi.encodeCall(L.pay,(B,1)),e,P.EpochMismatch.selector);}
 function test_RoutineGeneration() public {P.IntentEpochs memory e=routine();e.vaultGeneration=1;reject(address(l),abi.encodeCall(L.pay,(B,1)),e,P.EpochMismatch.selector);}
 function test_RoutineWithdrawalEpoch() public {P.IntentEpochs memory e=routine();e.withdrawalEpoch=1;reject(address(l),abi.encodeCall(L.pay,(B,1)),e,P.EpochMismatch.selector);}
 function test_StaleGeneration() public {P.IntentEpochs memory e=base();e.vaultGeneration=0;reject(address(v),abi.encodeCall(V.proposeWithdrawal,(B,1)),e,P.EpochMismatch.selector);}
 function test_StaleWithdrawalEpoch() public {P.IntentEpochs memory e=base();vm.prank(A);v.lock();reject(address(v),abi.encodeCall(V.proposeWithdrawal,(B,1)),e,P.EpochMismatch.selector);}
 function test_RotationUnusedEpoch() public {P.IntentEpochs memory e=rotation();e.withdrawalEpoch=1;reject(address(v),abi.encodeCall(V.proposeRotation,(B,D)),e,P.EpochMismatch.selector);}
 function hash(address t,bytes memory d,P.IntentEpochs memory e) internal view returns(bytes32 h){(,h)=p.classifyAndHash(A,t,d,e);}
 function test_AmountHash() public view {assertNotEq(hash(address(l),abi.encodeCall(L.pay,(B,1)),routine()),hash(address(l),abi.encodeCall(L.pay,(B,2)),routine()));}
 function test_RecipientHash() public view {assertNotEq(hash(address(l),abi.encodeCall(L.pay,(B,1)),routine()),hash(address(l),abi.encodeCall(L.pay,(C,1)),routine()));}
 function test_EpochHash() public {bytes memory d=abi.encodeCall(V.proposeUnlock,());bytes32 h=hash(address(v),d,base());vm.prank(A);v.lock();assertNotEq(h,hash(address(v),d,base()));}
 function test_RotationDuringLock() public {vm.prank(A);v.lock();uint256 id=rotate();check(address(v),abi.encodeCall(V.approve,(id)),rotation(),P.ActionKind.VaultApproveRotation);}
}

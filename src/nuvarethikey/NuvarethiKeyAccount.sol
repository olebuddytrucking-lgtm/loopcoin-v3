// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {NuvarethiKeyRegistry} from "./NuvarethiKeyRegistry.sol";
import {NuvarethiKeyPolicy} from "./NuvarethiKeyPolicy.sol";
import {NuvarethiKeyVerifier} from "./NuvarethiKeyVerifier.sol";
/// Experimental single-credential executor. No credential recovery yet.
contract NuvarethiKeyAccount is ReentrancyGuard {
 struct Enrollment {address initializer;bytes32 credentialId;uint256 qx;uint256 qy;uint256 salt;uint256 expiry;}
 struct Intent {address account;bytes32 credentialId;address target;bytes data;uint256 nonce;uint256 deadline;NuvarethiKeyPolicy.IntentEpochs epochs;}
 struct Assertion {bytes authenticatorData;string clientDataJSON;uint256 r;uint256 s;}
 bytes32 public constant DOMAIN_TYPEHASH=keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
 bytes32 public constant INTENT_TYPEHASH=keccak256("PasskeyIntent(address account,bytes32 credentialId,address target,bytes32 dataHash,uint256 nonce,uint256 deadline,uint256 accountKeyEpoch,uint256 vaultGeneration,uint256 withdrawalEpoch,bytes32 actionHash,bytes32 originPolicyHash)");
 bytes32 public constant ENROLL_TYPEHASH=keccak256("NuvarethiKeyInitialEnrollment(address account,bytes32 commitment,bytes32 originPolicyHash)");
 NuvarethiKeyRegistry public immutable registry;
 NuvarethiKeyPolicy public immutable policy;
 NuvarethiKeyVerifier public immutable verifier;
 bytes32 public immutable initialEnrollmentCommitment;
 bytes32 public immutable originPolicyHash;
 uint256 public immutable enrollmentDeadline;
 bool public initialized;
 error InvalidConfiguration(); error NotInitialized(); error AlreadyInitialized(); error UnauthorizedInitializer(); error EnrollmentCommitmentMismatch(); error Expired(); error InvalidAccount(); error InvalidNonce(); error CredentialUnavailable(); error InvalidAssertion(); error DownstreamExecutionFailed(bytes reason);
 event AccountInitialized(bytes32 indexed credentialId,uint256 epoch);
 event PasskeyActionExecuted(bytes32 indexed credentialId,NuvarethiKeyPolicy.ActionKind indexed action,address indexed target,bytes32 actionHash,uint256 nonce);
 constructor(NuvarethiKeyRegistry r,NuvarethiKeyPolicy p,string memory rpId,string memory origin,bytes32 commitment,address expected) {
  if(address(this)!=expected||address(r).code.length==0||address(p).code.length==0||commitment==0||address(p.registry())!=address(r)) revert InvalidConfiguration();
  registry=r;policy=p;verifier=new NuvarethiKeyVerifier(rpId,origin);
  originPolicyHash=keccak256(abi.encode(sha256(bytes(rpId)),keccak256(bytes(origin))));
  initialEnrollmentCommitment=commitment;enrollmentDeadline=block.timestamp+7 days;
 }
 function domainSeparator() public view returns(bytes32){return keccak256(abi.encode(DOMAIN_TYPEHASH,keccak256("Nuvarethi.NuvarethiKeyAccount"),keccak256("3"),block.chainid,address(this)));}
 function typed(bytes32 h) private view returns(bytes32){return keccak256(abi.encodePacked(hex"1901",domainSeparator(),h));}
 function enrollmentChallenge() public view returns(bytes32){return typed(keccak256(abi.encode(ENROLL_TYPEHASH,address(this),initialEnrollmentCommitment,originPolicyHash)));}
 function hashIntent(Intent calldata i,bytes32 actionHash) public view returns(bytes32){return typed(keccak256(abi.encode(INTENT_TYPEHASH,i.account,i.credentialId,i.target,keccak256(i.data),i.nonce,i.deadline,i.epochs.accountKeyEpoch,i.epochs.vaultGeneration,i.epochs.withdrawalEpoch,actionHash,originPolicyHash)));}
 function verify(bytes32 challenge,Assertion calldata a,uint256 x,uint256 y) private view {
  if(!verifier.verifyAssertion(challenge,a.authenticatorData,a.clientDataJSON,x,y,a.r,a.s)) revert InvalidAssertion();
 }
 function enrollInitialCredential(Enrollment calldata e,Assertion calldata a) external nonReentrant {
  if(initialized) revert AlreadyInitialized();
  if(msg.sender!=e.initializer) revert UnauthorizedInitializer();
  if(block.timestamp>e.expiry||block.timestamp>enrollmentDeadline) revert Expired();
  if(keccak256(abi.encode(e))!=initialEnrollmentCommitment) revert EnrollmentCommitmentMismatch();
  verify(enrollmentChallenge(),a,e.qx,e.qy);
  initialized=true;
  uint256 epoch=registry.registerCredential(e.credentialId,e.qx,e.qy);
  emit AccountInitialized(e.credentialId,epoch);
 }
 function executeWithPasskey(Intent calldata i,Assertion calldata a) external nonReentrant returns(bytes memory result){
  if(!initialized) revert NotInitialized();
  if(i.account!=address(this)) revert InvalidAccount();
  if(block.timestamp>i.deadline) revert Expired();
  if(i.nonce!=registry.nonces(address(this))) revert InvalidNonce();
  (bool exists,bool active,uint256 x,uint256 y)=registry.getCredential(address(this),i.credentialId);
  if(!exists||!active) revert CredentialUnavailable();
  (NuvarethiKeyPolicy.ActionKind action,bytes32 h)=policy.classifyAndHash(address(this),i.target,i.data,i.epochs);
  verify(hashIntent(i,h),a,x,y);
  registry.consumeNonce(address(this),i.nonce);
  (bool ok,bytes memory out)=i.target.call(i.data);
  if(!ok) revert DownstreamExecutionFailed(out);
  emit PasskeyActionExecuted(i.credentialId,action,i.target,h,i.nonce);
  return out;
 }
}

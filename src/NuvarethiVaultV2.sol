// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
/// Experimental NUVRTH-only vault. No arbitrary calls or upgrade authority.
/// Two compromised signers can steal after delay; one malicious signer can veto indefinitely.
contract NuvarethiVaultV2 is ReentrancyGuard {
 using SafeERC20 for IERC20;
 enum Kind { Withdrawal, Rotation, Unlock }
 struct Operation { Kind kind; address target; address replacement; uint256 amount; uint256 generation; uint256 ready; uint8 votes; bool closed; }
 IERC20 public immutable token;
 uint256 public constant WITHDRAWAL_DELAY=2 days;
 uint256 public constant ROTATION_DELAY=14 days;
 uint256 public constant UNLOCK_DELAY=2 days;
 uint256 public constant WINDOW=7 days;
 address[3] public signers;
 uint256 public generation;
 uint256 public nonce;
 bool public locked;
 mapping(uint256=>Operation) public operations;
 mapping(uint256=>mapping(address=>bool)) public approved;
 event Proposed(uint256 indexed id,Kind kind,address target,address replacement,uint256 amount);
 event Approved(uint256 indexed id,address indexed signer,uint256 ready);
 event Closed(uint256 indexed id,bool executed);
 event LockChanged(bool locked,uint256 generation);
 event Rotated(address indexed oldSigner,address indexed newSigner,uint256 generation);
 constructor(IERC20 t,address[3] memory s) {
  require(address(t).code.length>0);
  require(s[0]!=address(0)&&s[1]!=address(0)&&s[2]!=address(0)&&s[0]!=s[1]&&s[0]!=s[2]&&s[1]!=s[2]);
  token=t;signers=s;
 }
 function isSigner(address a) public view returns(bool){return a==signers[0]||a==signers[1]||a==signers[2];}
 modifier onlySigner(){require(isSigner(msg.sender));_;}
 function proposeWithdrawal(address recipient,uint256 amount) external onlySigner returns(uint256){
  require(!locked&&recipient!=address(0)&&recipient!=address(this)&&amount>0);
  return _propose(Kind.Withdrawal,recipient,address(0),amount);
 }
 function proposeRotation(address oldSigner,address newSigner) external onlySigner returns(uint256){
  require(isSigner(oldSigner)&&newSigner!=address(0)&&!isSigner(newSigner)&&newSigner!=address(this));
  return _propose(Kind.Rotation,oldSigner,newSigner,0);
 }
 function proposeUnlock() external onlySigner returns(uint256){require(locked);return _propose(Kind.Unlock,address(0),address(0),0);}
 function _propose(Kind kind,address target,address replacement,uint256 amount) private returns(uint256 id){
  id=++nonce;operations[id]=Operation(kind,target,replacement,amount,generation,0,0,false);
  emit Proposed(id,kind,target,replacement,amount);
 }
 function approve(uint256 id) external onlySigner {
  Operation storage o=operations[id];
  require(id>0&&id<=nonce&&!o.closed&&o.generation==generation&&!approved[id][msg.sender]);
  require(o.kind!=Kind.Withdrawal||!locked);
  approved[id][msg.sender]=true;o.votes++;
  if(o.votes==2)o.ready=block.timestamp+(o.kind==Kind.Rotation?ROTATION_DELAY:o.kind==Kind.Unlock?UNLOCK_DELAY:WITHDRAWAL_DELAY);
  emit Approved(id,msg.sender,o.ready);
 }
 function cancel(uint256 id) external onlySigner {
  require(id>0&&id<=nonce&&!operations[id].closed);operations[id].closed=true;emit Closed(id,false);
 }
 function lock() external onlySigner {
  require(!locked);locked=true;generation++;emit LockChanged(true,generation);
 }
 function execute(uint256 id) external nonReentrant {
  Operation storage o=operations[id];
  require(id>0&&id<=nonce&&!o.closed&&o.generation==generation&&o.votes>=2&&o.ready!=0&&block.timestamp>=o.ready&&block.timestamp<=o.ready+WINDOW);
  o.closed=true;
  if(o.kind==Kind.Withdrawal){require(!locked);token.safeTransfer(o.target,o.amount);}
  else if(o.kind==Kind.Rotation){
   require(isSigner(o.target)&&o.replacement!=address(0)&&!isSigner(o.replacement));
   for(uint256 j;j<3;j++){if(signers[j]==o.target){signers[j]=o.replacement;break;}}
   generation++;emit Rotated(o.target,o.replacement,generation);
  }else{require(locked);locked=false;generation++;emit LockChanged(false,generation);}
  emit Closed(id,true);
 }
}

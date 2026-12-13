// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {LoopLimit} from "../LoopLimit.sol";
import {LoopVaultV3} from "../LoopVaultV3.sol";
import {LoopKeyRegistry} from "./LoopKeyRegistry.sol";
/// @notice Classification and epoch commitment only; does not authenticate or execute.
contract LoopKeyPolicy {
    enum ActionKind {None,LimitPay,LimitLock,LimitUnlock,VaultProposeWithdrawal,VaultApproveWithdrawal,VaultCancelWithdrawal,VaultProposeRotation,VaultApproveRotation,VaultCancelRotation,VaultEmergencyLock,VaultProposeUnlock,VaultApproveUnlock,VaultCancelUnlock}
    struct IntentEpochs {uint256 accountKeyEpoch;uint256 vaultGeneration;uint256 withdrawalEpoch;}
    error InvalidTarget();
    error EmptyCalldata();
    error UnsupportedSelector(bytes4 selector);
    error InvalidActionParameters();
    error NonexistentOperation(uint256 id);
    error EpochMismatch();
    bytes32 public constant ACTION_TYPEHASH=keccak256("LoopKeyAction(uint8 action,address target,bytes32 calldataHash,uint256 accountKeyEpoch,uint256 vaultGeneration,uint256 withdrawalEpoch)");
    LoopLimit public immutable loopLimit;
    LoopVaultV3 public immutable loopVault;
    LoopKeyRegistry public immutable registry;
    constructor(LoopLimit l,LoopVaultV3 v,LoopKeyRegistry r) {
        if(address(l).code.length==0||address(v).code.length==0||address(r).code.length==0||address(l)==address(v)) revert InvalidTarget();
        loopLimit=l;loopVault=v;registry=r;
    }
    function classifyAndHash(address account,address target,bytes calldata data,IntentEpochs calldata e) external view returns(ActionKind action,bytes32 actionHash) {
        if(data.length<4) revert EmptyCalldata();
        bytes4 sel=bytes4(data[:4]);
        bytes calldata p=data[4:];
        if(target==address(loopLimit)) action=limitAction(sel,p);
        else if(target==address(loopVault)) action=vaultAction(sel,p);
        else revert InvalidTarget();
        uint256 k=registry.accountKeyEpoch(account);
        if(k==0||e.accountKeyEpoch!=k) revert EpochMismatch();
        if(target==address(loopLimit)) {
            if(e.vaultGeneration!=0||e.withdrawalEpoch!=0) revert EpochMismatch();
        } else {
            bool rotation=action==ActionKind.VaultProposeRotation||action==ActionKind.VaultApproveRotation||action==ActionKind.VaultCancelRotation;
            if(e.vaultGeneration!=loopVault.generation()||e.withdrawalEpoch!=(rotation?0:loopVault.withdrawalEpoch())) revert EpochMismatch();
        }
        actionHash=keccak256(abi.encode(ACTION_TYPEHASH,uint8(action),target,keccak256(data),e.accountKeyEpoch,e.vaultGeneration,e.withdrawalEpoch));
    }
    function addr(bytes calldata p,uint256 offset) private pure returns(address a) {
        uint256 w=uint256(bytes32(p[offset:offset+32]));
        if(w==0||w>type(uint160).max) revert InvalidActionParameters();
        a=address(uint160(w));
    }
    function payment(bytes calldata p,address target) private pure {
        if(p.length!=64) revert InvalidActionParameters();
        if(addr(p,0)==target||uint256(bytes32(p[32:64]))==0) revert InvalidActionParameters();
    }
    function limitAction(bytes4 sel,bytes calldata p) private view returns(ActionKind) {
        if(sel==LoopLimit.pay.selector) {payment(p,address(loopLimit));return ActionKind.LimitPay;}
        if(sel==LoopLimit.setLocked.selector) {
            if(p.length!=32) revert InvalidActionParameters();
            uint256 w=uint256(bytes32(p));
            if(w>1) revert InvalidActionParameters();
            return w==1?ActionKind.LimitLock:ActionKind.LimitUnlock;
        }
        revert UnsupportedSelector(sel);
    }
    function vaultAction(bytes4 sel,bytes calldata p) private view returns(ActionKind) {
        if(sel==LoopVaultV3.proposeWithdrawal.selector) {payment(p,address(loopVault));return ActionKind.VaultProposeWithdrawal;}
        if(sel==LoopVaultV3.proposeRotation.selector) {
            if(p.length!=64) revert InvalidActionParameters();
            address a=addr(p,0);address b=addr(p,32);
            if(a==b||b==address(loopVault)) revert InvalidActionParameters();
            return ActionKind.VaultProposeRotation;
        }
        if(sel==LoopVaultV3.lock.selector||sel==LoopVaultV3.proposeUnlock.selector) {
            if(p.length!=0) revert InvalidActionParameters();
            return sel==LoopVaultV3.lock.selector?ActionKind.VaultEmergencyLock:ActionKind.VaultProposeUnlock;
        }
        if(sel==LoopVaultV3.approve.selector||sel==LoopVaultV3.voteCancel.selector) {
            if(p.length!=32) revert InvalidActionParameters();
            uint256 id=uint256(bytes32(p));
            if(id==0||id>loopVault.nonce()) revert NonexistentOperation(id);
            (LoopVaultV3.Kind kind,,,,,,,,,,,)=loopVault.operations(id);
            bool a=sel==LoopVaultV3.approve.selector;
            if(kind==LoopVaultV3.Kind.Withdrawal) return a?ActionKind.VaultApproveWithdrawal:ActionKind.VaultCancelWithdrawal;
            if(kind==LoopVaultV3.Kind.Rotation) return a?ActionKind.VaultApproveRotation:ActionKind.VaultCancelRotation;
            return a?ActionKind.VaultApproveUnlock:ActionKind.VaultCancelUnlock;
        }
        revert UnsupportedSelector(sel);
    }
}

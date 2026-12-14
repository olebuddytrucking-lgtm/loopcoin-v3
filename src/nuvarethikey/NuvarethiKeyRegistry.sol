// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {NuvarethiKeyP256} from "./NuvarethiKeyP256.sol";
/// @notice Account-scoped storage primitive; account must authenticate its own calls.
contract NuvarethiKeyRegistry {
    struct CredentialRecord {bool exists; bool active; uint256 qx; uint256 qy;}
    error InvalidCredentialId();
    error InvalidPublicKey();
    error CredentialAlreadyExists();
    error DuplicatePublicKey(uint256 qx,uint256 qy);
    error CredentialNotFound();
    error CredentialNotActive();
    error LastActiveCredentialProtected();
    error UnauthorizedNonceCaller();
    error InvalidNonce(uint256 expected,uint256 actual);
    event CredentialRegistered(address indexed account,bytes32 indexed credentialId,uint256 accountEpoch,uint256 activeCount,uint256 qx,uint256 qy);
    event CredentialRevoked(address indexed account,bytes32 indexed credentialId,uint256 newAccountEpoch,uint256 remainingActiveCount);
    event CredentialReplaced(address indexed account,bytes32 indexed oldCredentialId,bytes32 indexed newCredentialId,uint256 newAccountEpoch,uint256 qx,uint256 qy);
    event NonceConsumed(address indexed account,uint256 consumedNonce,uint256 nextNonce);
    mapping(address=>mapping(bytes32=>CredentialRecord)) private credentials;
    mapping(address=>mapping(bytes32=>bool)) private usedKeys;
    mapping(address=>uint256) public activeCredentialCount;
    mapping(address=>uint256) public accountKeyEpoch;
    mapping(address=>uint256) public nonces;
    function validate(bytes32 id,uint256 x,uint256 y) private view returns(bytes32 h) {
        if(id==0) revert InvalidCredentialId();
        if(!NuvarethiKeyP256.isValidPublicKey(x,y)) revert InvalidPublicKey();
        if(credentials[msg.sender][id].exists) revert CredentialAlreadyExists();
        h=keccak256(abi.encode(x,y));
        if(usedKeys[msg.sender][h]) revert DuplicatePublicKey(x,y);
    }
    function registerCredential(bytes32 id,uint256 x,uint256 y) external returns(uint256 epoch) {
        bytes32 h=validate(id,x,y);
        usedKeys[msg.sender][h]=true;
        credentials[msg.sender][id]=CredentialRecord(true,true,x,y);
        epoch=++accountKeyEpoch[msg.sender];
        uint256 count=++activeCredentialCount[msg.sender];
        emit CredentialRegistered(msg.sender,id,epoch,count,x,y);
    }
    function active(bytes32 id) private view returns(CredentialRecord storage c) {
        c=credentials[msg.sender][id];
        if(!c.exists) revert CredentialNotFound();
        if(!c.active) revert CredentialNotActive();
    }
    function revokeCredential(bytes32 id) external returns(uint256 epoch) {
        CredentialRecord storage c=active(id);
        if(activeCredentialCount[msg.sender]<=1) revert LastActiveCredentialProtected();
        c.active=false;
        uint256 count=--activeCredentialCount[msg.sender];
        epoch=++accountKeyEpoch[msg.sender];
        emit CredentialRevoked(msg.sender,id,epoch,count);
    }
    function replaceCredential(bytes32 oldId,bytes32 newId,uint256 x,uint256 y) external returns(uint256 epoch) {
        if(oldId==newId) revert InvalidCredentialId();
        bytes32 h=validate(newId,x,y);
        CredentialRecord storage c=active(oldId);
        c.active=false;
        usedKeys[msg.sender][h]=true;
        credentials[msg.sender][newId]=CredentialRecord(true,true,x,y);
        epoch=++accountKeyEpoch[msg.sender];
        emit CredentialReplaced(msg.sender,oldId,newId,epoch,x,y);
    }
    function consumeNonce(address account,uint256 expected) external {
        if(msg.sender!=account) revert UnauthorizedNonceCaller();
        uint256 n=nonces[account];
        if(n!=expected) revert InvalidNonce(n,expected);
        nonces[account]=n+1;
        emit NonceConsumed(account,n,n+1);
    }
    function canAuthorizeAtEpoch(address account,bytes32 id,uint256 epoch) external view returns(bool) {
        return credentials[account][id].active && epoch==accountKeyEpoch[account];
    }
    function getCredential(address account,bytes32 id) external view returns(bool,bool,uint256,uint256) {
        CredentialRecord storage c=credentials[account][id];
        return(c.exists,c.active,c.qx,c.qy);
    }
}

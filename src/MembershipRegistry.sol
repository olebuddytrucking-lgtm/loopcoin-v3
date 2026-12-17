// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Checkpoints} from "@openzeppelin/contracts/utils/structs/Checkpoints.sol";
contract MembershipRegistry is AccessControl {
    using Checkpoints for Checkpoints.Trace208;
    bytes32 public constant REGISTRAR_ROLE = keccak256("REGISTRAR_ROLE");
    enum Status { None, Active, Suspended, Revoked }
    mapping(address => Status) public statusOf;
    mapping(address => Checkpoints.Trace208) private history;
    Checkpoints.Trace208 private counts;
    uint208 public activeMemberCount;
    event MembershipChanged(address indexed member, Status status);
    constructor(address admin) { require(admin != address(0)); _grantRole(DEFAULT_ADMIN_ROLE, admin); }
    function setRegistrar(address registrar, bool enabled) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(registrar != address(0));
        if(enabled) _grantRole(REGISTRAR_ROLE, registrar); else _revokeRole(REGISTRAR_ROLE, registrar);
    }
    function approveMember(address member) external onlyRole(REGISTRAR_ROLE) { _set(member, Status.Active); }
    function suspendMember(address member) external onlyRole(REGISTRAR_ROLE) { require(statusOf[member] == Status.Active); _set(member, Status.Suspended); }
    function revokeMember(address member) external onlyRole(REGISTRAR_ROLE) { require(statusOf[member] == Status.Active || statusOf[member] == Status.Suspended); _set(member, Status.Revoked); }
    function _set(address member, Status next) private {
        require(member != address(0) && statusOf[member] != next && block.number <= type(uint48).max);
        bool was = statusOf[member] == Status.Active;
        bool active = next == Status.Active;
        statusOf[member] = next;
        if(was != active) {
            if(active) activeMemberCount++; else activeMemberCount--;
            history[member].push(uint48(block.number), active ? 1 : 0);
            counts.push(uint48(block.number), activeMemberCount);
        }
        emit MembershipChanged(member, next);
    }
    function isActiveMember(address member) external view returns(bool) { return statusOf[member] == Status.Active; }
    function isActiveMemberAt(address member, uint48 snapshot) external view returns(bool) { require(snapshot < block.number); return history[member].upperLookupRecent(snapshot) == 1; }
    function activeMemberCountAt(uint48 snapshot) external view returns(uint256) { require(snapshot < block.number); return counts.upperLookupRecent(snapshot); }
}

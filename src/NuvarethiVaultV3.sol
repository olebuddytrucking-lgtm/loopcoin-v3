// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// Experimental. Two compromised signers can authorize theft; two lost keys can strand funds.
contract NuvarethiVaultV3 is ReentrancyGuard {
    using SafeERC20 for IERC20;
    uint256 public constant WITHDRAWAL_DELAY = 2 days;
    uint256 public constant ROTATION_DELAY = 14 days;
    uint256 public constant UNLOCK_DELAY = 2 days;
    uint256 public constant WINDOW = 7 days;
    uint256 public constant APPROVAL_WINDOW = 7 days;
    enum Kind { Withdrawal, Rotation, Unlock }
    struct Operation {
        Kind kind;
        address target;
        address replacement;
        uint256 amount;
        uint256 generation;
        uint256 epoch;
        uint256 created;
        uint256 ready;
        uint8 votes;
        uint8 cancelVotes;
        bool canceled;
        bool executed;
    }
    IERC20 public immutable token;
    address[3] public signers;
    uint256 public generation = 1;
    uint256 public withdrawalEpoch;
    uint256 public nonce;
    bool public locked;
    mapping(uint256 => Operation) public operations;
    mapping(uint256 => mapping(address => bool)) public approved;
    mapping(uint256 => mapping(address => bool)) public cancelApproved;
    error NotSigner();
    error InvalidOperation();
    error InvalidSignerSet();
    error Closed();
    error Stale();
    error DuplicateVote();
    error Expired();
    error NoQuorum();
    error TooEarly();
    error Locked();
    event Proposed(uint256 indexed id, Kind kind, address target, address replacement, uint256 amount);
    event Approved(uint256 indexed id, address indexed signer, uint256 ready);
    event CancelVote(uint256 indexed id, address indexed signer, bool canceled);
    event Executed(uint256 indexed id);
    event LockChanged(bool locked, uint256 epoch);
    event Rotated(address indexed oldSigner, address indexed newSigner, uint256 generation);
    constructor(IERC20 t, address[3] memory s) {
        if (address(t).code.length == 0) revert InvalidOperation();
        for (uint256 i; i < 3; ++i) {
            if (s[i] == address(0) || s[i] == address(this)) revert InvalidSignerSet();
            for (uint256 j; j < i; ++j) if (s[i] == s[j]) revert InvalidSignerSet();
        }
        token = t;
        signers = s;
    }
    function isSigner(address a) public view returns (bool) {
        return a == signers[0] || a == signers[1] || a == signers[2];
    }
    modifier onlySigner() { if (!isSigner(msg.sender)) revert NotSigner(); _; }
    function proposeWithdrawal(address to, uint256 amount) external onlySigner returns (uint256) {
        if (locked) revert Locked();
        if (to == address(0) || to == address(this) || amount == 0) revert InvalidOperation();
        return _propose(Kind.Withdrawal,to,address(0),amount);
    }
    function proposeRotation(address oldSigner,address newSigner) external onlySigner returns (uint256) {
        if (!isSigner(oldSigner) || isSigner(newSigner) || newSigner == address(0) || newSigner == address(this)) revert InvalidSignerSet();
        return _propose(Kind.Rotation,oldSigner,newSigner,0);
    }
    function proposeUnlock() external onlySigner returns (uint256) {
        if (!locked) revert InvalidOperation();
        return _propose(Kind.Unlock,address(0),address(0),0);
    }
    function _propose(Kind k,address t,address r,uint256 a) private returns (uint256 id) {
        id = ++nonce;
        operations[id] = Operation(k,t,r,a,generation,withdrawalEpoch,block.timestamp,0,0,0,false,false);
        emit Proposed(id,k,t,r,a);
    }
    function _check(uint256 id) private view returns (Operation storage o) {
        if (id == 0 || id > nonce) revert InvalidOperation();
        o = operations[id];
        if (o.canceled || o.executed) revert Closed();
        if (o.generation != generation || (o.kind != Kind.Rotation && o.epoch != withdrawalEpoch)) revert Stale();
        if (block.timestamp > (o.ready == 0 ? o.created + APPROVAL_WINDOW : o.ready + WINDOW)) revert Expired();
    }
    function approve(uint256 id) external onlySigner {
        Operation storage o = _check(id);
        if (approved[id][msg.sender]) revert DuplicateVote();
        approved[id][msg.sender] = true;
        if (++o.votes == 2) o.ready = block.timestamp + (o.kind == Kind.Rotation ? ROTATION_DELAY : o.kind == Kind.Unlock ? UNLOCK_DELAY : WITHDRAWAL_DELAY);
        emit Approved(id,msg.sender,o.ready);
    }
    function voteCancel(uint256 id) external onlySigner {
        Operation storage o = _check(id);
        if (cancelApproved[id][msg.sender]) revert DuplicateVote();
        cancelApproved[id][msg.sender] = true;
        if (++o.cancelVotes == 2) o.canceled = true;
        emit CancelVote(id,msg.sender,o.canceled);
    }
    function lock() external onlySigner {
        if (locked) revert Locked();
        locked = true;
        ++withdrawalEpoch;
        emit LockChanged(true,withdrawalEpoch);
    }
    function execute(uint256 id) external nonReentrant {
        Operation storage o = _check(id);
        if (o.votes < 2) revert NoQuorum();
        if (block.timestamp < o.ready) revert TooEarly();
        o.executed = true;
        if (o.kind == Kind.Withdrawal) {
            if (locked) revert Locked();
            token.safeTransfer(o.target,o.amount);
        } else if (o.kind == Kind.Rotation) {
            if (!isSigner(o.target) || isSigner(o.replacement)) revert InvalidSignerSet();
            for (uint256 i; i < 3; ++i) if (signers[i] == o.target) { signers[i] = o.replacement; break; }
            ++generation;
            emit Rotated(o.target,o.replacement,generation);
        } else {
            if (!locked) revert InvalidOperation();
            locked = false;
            ++withdrawalEpoch;
            emit LockChanged(false,withdrawalEpoch);
        }
        emit Executed(id);
    }
}

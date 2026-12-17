// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
/// @notice Experimental fixed-signer vault for NUVRTH only. No arbitrary calls, allowances,
/// upgrades or administrator withdrawals. Lost signers can permanently strand funds.
contract NuvarethiVault is ReentrancyGuard {
    using SafeERC20 for IERC20;
    IERC20 public immutable token;
    address public immutable owner;
    address public immutable approver;
    uint256 public constant DELAY = 2 days;
    uint256 public constant WINDOW = 7 days;
    uint256 public nonce;
    bool public locked;
    struct Withdrawal { address recipient; uint256 amount; uint256 ready; bool approved; }
    mapping(uint256 => Withdrawal) public withdrawals;
    event Requested(uint256 indexed id,address indexed recipient,uint256 amount);
    event Approved(uint256 indexed id,uint256 ready);
    event Cancelled(uint256 indexed id);
    event Paid(uint256 indexed id);
    event LockChanged(bool locked);
    uint256 public generation;
    mapping(uint256=>uint256) public requestGeneration;
    bool public unlockRequested;
    constructor(IERC20 t,address a,address b) {
        require(address(t).code.length>0 && a!=address(0)&&b!=address(0)&&a!=b);
        token=t;owner=a;approver=b;
    }
    function request(address recipient,uint256 amount) external returns(uint256 id) {
        require(msg.sender==owner&&!locked&&recipient!=address(0)&&amount>0);
        id=++nonce;withdrawals[id]=Withdrawal(recipient,amount,0,false);requestGeneration[id]=generation;
        emit Requested(id,recipient,amount);
    }
    function approve(uint256 id) external {
        Withdrawal storage w=withdrawals[id];
        require(msg.sender==approver&&!locked&&w.amount>0&&!w.approved&&requestGeneration[id]==generation);
        w.approved=true;w.ready=block.timestamp+DELAY;emit Approved(id,w.ready);
    }
    function cancel(uint256 id) external {
        require(msg.sender==owner||msg.sender==approver);
        require(withdrawals[id].amount>0);delete withdrawals[id];emit Cancelled(id);
    }
    function execute(uint256 id) external nonReentrant {
        Withdrawal memory w=withdrawals[id];
        require(!locked&&w.approved&&requestGeneration[id]==generation&&block.timestamp>=w.ready&&block.timestamp<=w.ready+WINDOW);
        delete withdrawals[id];token.safeTransfer(w.recipient,w.amount);emit Paid(id);
    }
    function lock() external {
        require(msg.sender==owner||msg.sender==approver);
        locked=true;generation++;unlockRequested=false;emit LockChanged(true);
    }
    function requestUnlock() external {require(msg.sender==owner&&locked);unlockRequested=true;}
    function approveUnlock() external {
        require(msg.sender==approver&&locked&&unlockRequested);
        unlockRequested=false;locked=false;emit LockChanged(false);
    }
}

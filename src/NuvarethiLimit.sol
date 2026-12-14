// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
/// Experimental spending account. Owner must be a separately secured account.
/// No vault withdrawal authority. Fixed owner loss may strand funds.
contract NuvarethiLimit is ReentrancyGuard {
 using SafeERC20 for IERC20;
 IERC20 public immutable token;
 address public immutable owner;
 uint256 public immutable singleLimit;
 uint256 public immutable dailyLimit;
 uint256 public spent;
 uint256 public lastPayment;
 bool public locked;
 event Payment(address indexed recipient,uint256 amount);
 event LockChanged(bool locked);
 constructor(IERC20 t,address o,uint256 single,uint256 daily){
 require(address(t).code.length>0&&o!=address(0)&&single>0&&daily>=single);
 token=t;owner=o;singleLimit=single;dailyLimit=daily;
 }
 modifier onlyOwner(){require(msg.sender==owner);_;}
 function pay(address recipient,uint256 amount) external onlyOwner nonReentrant {
 require(!locked&&recipient!=address(0)&&recipient!=address(this)&&amount>0&&amount<=singleLimit);
 // Reset only after 24 hours without a successful payment. Conservative, not a calendar-day cap.
 if(block.timestamp>=lastPayment+1 days)spent=0;
 require(amount<=dailyLimit-spent);
 spent+=amount;lastPayment=block.timestamp;
 token.safeTransfer(recipient,amount);emit Payment(recipient,amount);
 }
 function setLocked(bool value) external onlyOwner {locked=value;emit LockChanged(value);}
}

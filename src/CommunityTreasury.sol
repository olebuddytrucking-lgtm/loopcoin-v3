// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
contract CommunityTreasury is AccessControl {
    using SafeERC20 for IERC20;
    bytes32 public constant GOVERNANCE_ROLE=keccak256("GOVERNANCE_ROLE");
    bytes32 public constant EMERGENCY_ROLE=keccak256("EMERGENCY_ROLE");
    IERC20 public immutable token;
    bool public grantsPaused;
    mapping(bytes32=>bool) public executedGrants;
    event GrantReleased(bytes32 indexed id,address indexed recipient,uint256 amount,bytes32 purpose);
    event PauseChanged(bool paused);
    constructor(IERC20 t,address admin) { require(address(t)!=address(0)&&admin!=address(0)); token=t; _grantRole(DEFAULT_ADMIN_ROLE,admin); }
    function releaseGrant(bytes32 id,address recipient,uint256 amount,bytes32 purpose) external onlyRole(GOVERNANCE_ROLE) {
        require(!grantsPaused && id!=bytes32(0) && !executedGrants[id] && recipient!=address(0) && amount>0 && purpose!=bytes32(0));
        executedGrants[id]=true; token.safeTransfer(recipient,amount); emit GrantReleased(id,recipient,amount,purpose);
    }
    function pauseGrants() external onlyRole(EMERGENCY_ROLE) { grantsPaused=true; emit PauseChanged(true); }
    function unpauseGrants() external onlyRole(GOVERNANCE_ROLE) { grantsPaused=false; emit PauseChanged(false); }
}

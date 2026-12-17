// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {NuvarethiToken} from "./NuvarethiToken.sol";
contract IssuanceController is AccessControl {
    bytes32 public constant GOVERNANCE_ROLE = keccak256("GOVERNANCE_ROLE");
    bytes32 public constant EMERGENCY_ROLE = keccak256("EMERGENCY_ROLE");
    NuvarethiToken public immutable token;
    address public immutable treasury;
    uint256 public immutable epochStart;
    uint256 public annualIssuanceLimit;
    mapping(uint256 => uint256) public mintedInEpoch;
    mapping(bytes32 => bool) public executedIssuances;
    bool public issuancePaused;
    event IssuanceExecuted(bytes32 indexed id, uint256 amount, uint256 epoch);
    event LimitChanged(uint256 limit);
    event PauseChanged(bool paused);
    constructor(NuvarethiToken t, address treasury_, uint256 limit, address admin) {
        require(address(t) != address(0) && treasury_ != address(0) && admin != address(0) && limit <= t.cap());
        token=t; treasury=treasury_; annualIssuanceLimit=limit; epochStart=block.timestamp;
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
    }
    function currentPeriod() public view returns(uint256) { return (block.timestamp-epochStart)/365 days; }
    function issueBudget(bytes32 id, uint256 amount) external onlyRole(GOVERNANCE_ROLE) {
        require(!issuancePaused && id != bytes32(0) && !executedIssuances[id] && amount > 0);
        uint256 epoch=currentPeriod();
        require(mintedInEpoch[epoch]+amount <= annualIssuanceLimit);
        executedIssuances[id]=true; mintedInEpoch[epoch]+=amount;
        token.mint(treasury,amount);
        emit IssuanceExecuted(id,amount,epoch);
    }
    function setAnnualIssuanceLimit(uint256 limit) external onlyRole(GOVERNANCE_ROLE) {
        require(limit <= token.cap() && limit >= mintedInEpoch[currentPeriod()]);
        annualIssuanceLimit=limit; emit LimitChanged(limit);
    }
    function pauseIssuance() external onlyRole(EMERGENCY_ROLE) { issuancePaused=true; emit PauseChanged(true); }
    function unpauseIssuance() external onlyRole(GOVERNANCE_ROLE) { issuancePaused=false; emit PauseChanged(false); }
}

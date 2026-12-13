// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {MerkleProof} from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
contract MigrationClaim is AccessControl {
    using SafeERC20 for IERC20;
    IERC20 public immutable token;
    address public immutable treasury;
    bytes32 public root;
    uint256 public allocation;
    uint256 public totalClaimed;
    uint64 public expiry;
    bool public closed;
    mapping(address=>bool) public claimed;
    event Configured(bytes32 root,uint256 allocation,uint64 expiry);
    event Migrated(address indexed oldWallet,address indexed newWallet,uint256 amount);
    event Closed(uint256 returned);
    constructor(IERC20 t,address treasury_,address governance) {
        require(address(t)!=address(0)&&treasury_!=address(0)&&governance!=address(0));
        token=t;treasury=treasury_;_grantRole(DEFAULT_ADMIN_ROLE,governance);
    }
    function configure(bytes32 root_,uint256 amount,uint64 expiry_) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(root==bytes32(0)&&root_!=bytes32(0)&&amount>0&&expiry_>block.timestamp&&token.balanceOf(address(this))>=amount);
        root=root_;allocation=amount;expiry=expiry_;emit Configured(root_,amount,expiry_);
    }
    function claim(address oldWallet,uint256 amount,bytes32[] calldata proof) external {
        require(root!=bytes32(0)&&!closed&&block.timestamp<=expiry&&oldWallet!=address(0)&&!claimed[oldWallet]&&amount>0&&totalClaimed+amount<=allocation);
        require(MerkleProof.verifyCalldata(proof,root,keccak256(bytes.concat(keccak256(abi.encode(oldWallet,msg.sender,amount))))));
        claimed[oldWallet]=true;totalClaimed+=amount;token.safeTransfer(msg.sender,amount);emit Migrated(oldWallet,msg.sender,amount);
    }
    function closeExpired() external {
        require(root!=bytes32(0)&&!closed&&block.timestamp>expiry);closed=true;uint256 amount=token.balanceOf(address(this));token.safeTransfer(treasury,amount);emit Closed(amount);
    }
}

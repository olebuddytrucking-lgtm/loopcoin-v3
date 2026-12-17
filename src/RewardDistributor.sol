// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {MerkleProof} from "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";
import {MembershipRegistry} from "./MembershipRegistry.sol";
contract RewardDistributor is AccessControl {
    using SafeERC20 for IERC20;
    struct Program { bytes32 root; uint256 remaining; uint64 expiry; bool closed; }
    IERC20 public immutable token;
    MembershipRegistry public immutable registry;
    address public immutable treasury;
    uint256 public reserved;
    mapping(bytes32=>Program) public programs;
    mapping(bytes32=>mapping(address=>bool)) public claimed;
    event ProgramCreated(bytes32 indexed id,bytes32 root,uint256 amount,uint64 expiry);
    event Claimed(bytes32 indexed id,address indexed member,uint256 amount);
    event Closed(bytes32 indexed id,uint256 returned);
    constructor(IERC20 t,MembershipRegistry r,address treasury_,address governance) {
        require(address(t)!=address(0)&&address(r)!=address(0)&&treasury_!=address(0)&&governance!=address(0));
        token=t;registry=r;treasury=treasury_;_grantRole(DEFAULT_ADMIN_ROLE,governance);
    }
    function createProgram(bytes32 id,bytes32 root,uint256 amount,uint64 expiry) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(id!=bytes32(0)&&root!=bytes32(0)&&programs[id].root==bytes32(0)&&amount>0&&expiry>block.timestamp&&token.balanceOf(address(this))>=reserved+amount);
        programs[id]=Program(root,amount,expiry,false);reserved+=amount;emit ProgramCreated(id,root,amount,expiry);
    }
    function claim(bytes32 id,uint256 amount,bytes32[] calldata proof) external {
        Program storage p=programs[id];
        require(p.root!=bytes32(0)&&!p.closed&&block.timestamp<=p.expiry&&!claimed[id][msg.sender]&&registry.isActiveMember(msg.sender)&&amount>0&&amount<=p.remaining);
        require(MerkleProof.verifyCalldata(proof,p.root,keccak256(bytes.concat(keccak256(abi.encode(id,msg.sender,amount))))));
        claimed[id][msg.sender]=true;p.remaining-=amount;reserved-=amount;token.safeTransfer(msg.sender,amount);emit Claimed(id,msg.sender,amount);
    }
    function closeExpired(bytes32 id) external {
        Program storage p=programs[id];require(p.root!=bytes32(0)&&!p.closed&&block.timestamp>p.expiry);
        p.closed=true;uint256 amount=p.remaining;p.remaining=0;reserved-=amount;token.safeTransfer(treasury,amount);emit Closed(id,amount);
    }
}

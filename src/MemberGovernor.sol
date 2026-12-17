// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {MembershipRegistry} from "./MembershipRegistry.sol";
contract MemberGovernor {
    struct Proposal { address target; bytes data; uint48 snapshot; uint64 end; uint64 eta; uint256 yes; uint256 no; bool executed; }
    MembershipRegistry public immutable registry;
    uint64 public immutable votingDuration;
    uint64 public immutable delay;
    uint16 public immutable quorumBps;
    uint256 public immutable minimumQuorum;
    uint256 public proposalCount;
    mapping(uint256=>Proposal) private proposals;
    mapping(uint256=>mapping(address=>bool)) public hasVoted;
    event Proposed(uint256 indexed id,address indexed proposer,address target,bytes32 descriptionHash);
    event Voted(uint256 indexed id,address indexed voter,bool support);
    event Queued(uint256 indexed id,uint64 eta);
    event Executed(uint256 indexed id);
    constructor(MembershipRegistry r,uint64 duration,uint64 delay_,uint16 quorum,uint256 minimum) {
        require(address(r)!=address(0)&&duration>=1 days&&delay_>=2 days&&quorum>0&&quorum<=10000&&minimum>0);
        registry=r; votingDuration=duration; delay=delay_; quorumBps=quorum; minimumQuorum=minimum;
    }
    function propose(address target,bytes calldata data,bytes32 descriptionHash) external returns(uint256 id) {
        require(block.number>0 && block.number<=type(uint48).max && registry.isActiveMember(msg.sender) && target.code.length>0 && descriptionHash!=bytes32(0));
        uint48 snapshot=uint48(block.number-1);
        require(registry.isActiveMemberAt(msg.sender,snapshot));
        id=++proposalCount;
        Proposal storage p=proposals[id]; p.target=target;p.data=data;p.snapshot=snapshot;p.end=uint64(block.timestamp+votingDuration);
        emit Proposed(id,msg.sender,target,descriptionHash);
    }
    function castVote(uint256 id,bool support) external {
        Proposal storage p=proposals[id];
        require(p.target!=address(0)&&block.timestamp<p.end&&!hasVoted[id][msg.sender]&&registry.isActiveMemberAt(msg.sender,p.snapshot));
        hasVoted[id][msg.sender]=true; if(support)p.yes++;else p.no++; emit Voted(id,msg.sender,support);
    }
    function queue(uint256 id) external {
        Proposal storage p=proposals[id];
        require(p.target!=address(0)&&block.timestamp>=p.end&&block.timestamp<=uint256(p.end)+30 days&&p.eta==0);
        uint256 q=(registry.activeMemberCountAt(p.snapshot)*quorumBps+9999)/10000;
        require(p.yes>p.no&&p.yes+p.no>=q&&p.yes+p.no>=minimumQuorum);
        p.eta=uint64(block.timestamp+delay);emit Queued(id,p.eta);
    }
    function execute(uint256 id) external {
        Proposal storage p=proposals[id];
        require(p.eta!=0&&!p.executed&&block.timestamp>=p.eta&&block.timestamp<=uint256(p.eta)+30 days);
        p.executed=true;(bool ok,)=p.target.call(p.data);require(ok);emit Executed(id);
    }
    function proposal(uint256 id) external view returns(Proposal memory){return proposals[id];}
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Script,console2} from "forge-std/Script.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {MembershipRegistry} from "../src/MembershipRegistry.sol";
import {IssuanceController} from "../src/IssuanceController.sol";
import {CommunityTreasury} from "../src/CommunityTreasury.sol";
import {MemberGovernor} from "../src/MemberGovernor.sol";
import {RewardDistributor} from "../src/RewardDistributor.sol";
import {MigrationClaim} from "../src/MigrationClaim.sol";
contract Deploy is Script {
 function run() external {
  require(block.chainid==84532 || block.chainid==31337,"testnet only");
  uint256 key=vm.envUint("PRIVATE_KEY");address admin=vm.addr(key);
  address registrar=vm.envAddress("REGISTRAR");address emergency=vm.envAddress("EMERGENCY");
  address[] memory founders=vm.envAddress("FOUNDERS",",");
  require(registrar!=address(0)&&emergency!=address(0)&&registrar!=admin&&emergency!=admin&&registrar!=emergency&&founders.length>=3);
  for(uint256 j;j<founders.length;j++){require(founders[j]!=address(0)&&founders[j]!=admin);for(uint256 k;k<j;k++)require(founders[j]!=founders[k]);}
  vm.startBroadcast(key);
  NuvarethiToken t=new NuvarethiToken(vm.envUint("HARD_CAP"),admin);
  MembershipRegistry r=new MembershipRegistry(admin);
  r.setRegistrar(admin,true);for(uint256 j;j<founders.length;j++)r.approveMember(founders[j]);r.setRegistrar(admin,false);r.setRegistrar(registrar,true);
  MemberGovernor g=new MemberGovernor(r,7 days,2 days,2000,3);
  CommunityTreasury tr=new CommunityTreasury(t,admin);
  IssuanceController i=new IssuanceController(t,address(tr),vm.envUint("ANNUAL_LIMIT"),admin);
  t.sealIssuer(address(i));
  i.grantRole(i.GOVERNANCE_ROLE(),address(g));i.grantRole(i.EMERGENCY_ROLE(),emergency);
  tr.grantRole(tr.GOVERNANCE_ROLE(),address(g));tr.grantRole(tr.EMERGENCY_ROLE(),emergency);
  RewardDistributor rewards=new RewardDistributor(t,r,address(tr),address(g));
  MigrationClaim migration=new MigrationClaim(t,address(tr),address(g));
  i.grantRole(i.DEFAULT_ADMIN_ROLE(),address(g));i.renounceRole(i.DEFAULT_ADMIN_ROLE(),admin);
  tr.grantRole(tr.DEFAULT_ADMIN_ROLE(),address(g));tr.renounceRole(tr.DEFAULT_ADMIN_ROLE(),admin);
  r.grantRole(r.DEFAULT_ADMIN_ROLE(),address(g));r.renounceRole(r.DEFAULT_ADMIN_ROLE(),admin);
  vm.stopBroadcast();
  console2.log("token",address(t));console2.log("registry",address(r));console2.log("governor",address(g));console2.log("treasury",address(tr));console2.log("issuance",address(i));console2.log("rewards",address(rewards));console2.log("migration",address(migration));
 }
}

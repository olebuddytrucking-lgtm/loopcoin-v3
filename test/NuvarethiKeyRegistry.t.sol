// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {NuvarethiKeyRegistry as R} from "../src/nuvarethikey/NuvarethiKeyRegistry.sol";
contract NuvarethiKeyRegistryTest is Test {
    R reg;
    address constant A=address(0xA);
    address constant B=address(0xB);
    bytes32 constant I=bytes32(uint256(1));
    bytes32 constant J=bytes32(uint256(2));
    bytes32 constant K=bytes32(uint256(3));
    uint256 constant X=0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296;
    uint256 constant Y=0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5;
    uint256 constant P=0xffffffff00000001000000000000000000000000ffffffffffffffffffffffff;
    uint256 constant X2=0x7cf27b188d034f7e8a52380304b51ac3c08969e277f21b35a60b48fc47669978;
    uint256 constant Y2=0x07775510db8ed040293d9ac69f7430dbba7dade63ce982299e04b79d227873d1;
    function setUp() public {reg=new R();vm.prank(A);reg.registerCredential(I,X,Y);}
    function backup() internal {vm.prank(A);reg.registerCredential(J,X2,Y2);}
    function testRegistration() public view {(bool e,bool a,uint256 x,uint256 y)=reg.getCredential(A,I);assertTrue(e&&a);assertEq(x,X);assertEq(y,Y);assertEq(reg.activeCredentialCount(A),1);assertEq(reg.accountKeyEpoch(A),1);}
    function testIsolation() public {vm.prank(B);reg.registerCredential(I,X,Y);assertEq(reg.activeCredentialCount(B),1);assertEq(reg.activeCredentialCount(A),1);}
    function testUnauthorizedMutation() public {vm.prank(B);vm.expectRevert(R.CredentialNotFound.selector);reg.revokeCredential(I);assertTrue(reg.canAuthorizeAtEpoch(A,I,1));}
    function testInvalidKey() public {vm.prank(A);vm.expectRevert(R.InvalidPublicKey.selector);reg.registerCredential(J,1,2);}
    function testDuplicateId() public {vm.prank(A);vm.expectRevert(R.CredentialAlreadyExists.selector);reg.registerCredential(I,X2,Y2);}
    function testRevocation() public {backup();vm.prank(A);reg.revokeCredential(I);(bool e,bool a,,)=reg.getCredential(A,I);assertTrue(e);assertFalse(a);assertEq(reg.activeCredentialCount(A),1);}
    function testEpochProgression() public {backup();assertEq(reg.accountKeyEpoch(A),2);vm.prank(A);reg.revokeCredential(I);assertEq(reg.accountKeyEpoch(A),3);vm.prank(A);reg.replaceCredential(J,K,X,P-Y);assertEq(reg.accountKeyEpoch(A),4);}
    function testStaleEpoch() public {backup();assertFalse(reg.canAuthorizeAtEpoch(A,I,1));assertTrue(reg.canAuthorizeAtEpoch(A,I,2));vm.prank(A);reg.revokeCredential(I);assertFalse(reg.canAuthorizeAtEpoch(A,J,2));assertTrue(reg.canAuthorizeAtEpoch(A,J,3));assertFalse(reg.canAuthorizeAtEpoch(A,I,3));}
    function testLastCredential() public {vm.prank(A);vm.expectRevert(R.LastActiveCredentialProtected.selector);reg.revokeCredential(I);assertTrue(reg.canAuthorizeAtEpoch(A,I,1));}
    function testAtomicReplacement() public {vm.prank(A);reg.replaceCredential(I,J,X2,Y2);assertEq(reg.activeCredentialCount(A),1);assertFalse(reg.canAuthorizeAtEpoch(A,I,2));assertTrue(reg.canAuthorizeAtEpoch(A,J,2));}
    function testUnauthorizedNonce() public {vm.prank(B);vm.expectRevert(R.UnauthorizedNonceCaller.selector);reg.consumeNonce(A,0);assertEq(reg.nonces(A),0);}
    function testReplay() public {vm.prank(A);reg.consumeNonce(A,0);vm.prank(A);vm.expectRevert(abi.encodeWithSelector(R.InvalidNonce.selector,1,0));reg.consumeNonce(A,0);assertEq(reg.nonces(A),1);}
    error Downstream();
    function consumeThenRevert() external {reg.consumeNonce(address(this),0);revert Downstream();}
    function testNonceRollback() public {vm.expectRevert(Downstream.selector);this.consumeThenRevert();assertEq(reg.nonces(address(this)),0);}
    function testBackupPreserved() public {backup();vm.prank(A);reg.replaceCredential(I,K,X,P-Y);assertTrue(reg.canAuthorizeAtEpoch(A,J,3));assertTrue(reg.canAuthorizeAtEpoch(A,K,3));assertEq(reg.activeCredentialCount(A),2);}
    function testDuplicateKey() public {vm.prank(A);vm.expectRevert(abi.encodeWithSelector(R.DuplicatePublicKey.selector,X,Y));reg.registerCredential(J,X,Y);backup();vm.prank(A);reg.revokeCredential(I);vm.prank(A);vm.expectRevert(abi.encodeWithSelector(R.DuplicatePublicKey.selector,X,Y));reg.registerCredential(K,X,Y);}
    function testInvalidReplacementRollback() public {vm.prank(A);vm.expectRevert(R.InvalidPublicKey.selector);reg.replaceCredential(I,J,1,2);assertTrue(reg.canAuthorizeAtEpoch(A,I,1));assertEq(reg.activeCredentialCount(A),1);(bool e,,,)=reg.getCredential(A,J);assertFalse(e);}
}

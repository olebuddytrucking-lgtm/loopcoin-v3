// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {WebAuthnVectors as V} from "./helpers/WebAuthnVectors.sol";
import {LoopKeyVerifier} from "../src/loopkey/LoopKeyVerifier.sol";
import {LoopKeyP256} from "../src/loopkey/LoopKeyP256.sol";
contract LoopKeyVerifierTest is Test {
    LoopKeyVerifier verifier;
    function setUp() public {verifier=new LoopKeyVerifier("loopcoin.example","https://loopcoin.example");}
    function check(V.Fixture memory f,bytes4 err) internal {
        bytes32 d=sha256(abi.encodePacked(f.authenticatorData,sha256(bytes(f.clientDataJSON))));
        assertEq(d,f.signedDigest);
        assertTrue(LoopKeyP256.verify(d,f.r,f.s,f.qx,f.qy));
        assertEq(f.shouldAccept,err==bytes4(0));
        if(err!=bytes4(0)) vm.expectRevert(err);
        bool ok=verifier.verifyAssertion(f.challenge,f.authenticatorData,f.clientDataJSON,f.qx,f.qy,f.r,f.s);
        if(err==bytes4(0)) assertTrue(ok);
    }
    function test_standardPasskey() public {check(V.standardPasskeyVector(),bytes4(0));}
    function test_backupEligiblePasskey() public {check(V.backupEligiblePasskeyVector(),bytes4(0));}
    function test_backedUpPasskey() public {check(V.backedUpPasskeyVector(),bytes4(0));}
    function test_wrongOrigin() public {check(V.wrongOriginVector(),LoopKeyVerifier.OriginMismatch.selector);}
    function test_wrongRpId() public {check(V.wrongRpIdVector(),LoopKeyVerifier.RpIdHashMismatch.selector);}
    function test_wrongChallenge() public {check(V.wrongChallengeVector(),LoopKeyVerifier.ChallengeMismatch.selector);}
    function test_duplicateJsonKeys() public {check(V.duplicateJsonKeysVector(),LoopKeyVerifier.InvalidClientData.selector);}
    function test_nestedFieldSubstitution() public {check(V.nestedFieldSubstitutionVector(),LoopKeyVerifier.InvalidClientData.selector);}
    function test_malformedJson() public {check(V.malformedJsonVector(),LoopKeyVerifier.InvalidClientData.selector);}
    function test_paddedBase64UrlChallenge() public {check(V.paddedBase64UrlChallengeVector(),LoopKeyVerifier.ChallengeMismatch.selector);}
    function test_nonCanonicalTrailingBits() public {check(V.nonCanonicalTrailingBitsVector(),LoopKeyVerifier.ChallengeMismatch.selector);}
    function test_missingUp() public {check(V.missingUpVector(),LoopKeyVerifier.UserPresenceRequired.selector);}
    function test_missingUv() public {check(V.missingUvVector(),LoopKeyVerifier.UserVerificationRequired.selector);}
    function test_crossOriginAssertion() public {check(V.crossOriginAssertionVector(),LoopKeyVerifier.UnsupportedCrossOrigin.selector);}
    function test_invalidBackupFlags() public {check(V.invalidBackupFlagsVector(),LoopKeyVerifier.InvalidFlags.selector);}

    function test_ExplicitSameOrigin() public {
        V.Fixture memory f=V.standardPasskeyVector();
        f.clientDataJSON="{\"type\":\"webauthn.get\",\"challenge\":\"9DiyHTN8j8BDVd3m9g_bIO5LtiBSvkqrdgyviQDvfuI\",\"origin\":\"https://loopcoin.example\",\"crossOrigin\":false}";
        f.signedDigest=0x6b4408cfc8583c715c679281da03031eabb8f5b0eadeea7ba8dfccbc92a2aae1;
        f.r=0xeca7cefc50fef13fe2ea80defcb8d1a03f1ac920b732e29ea745f1b867fabab3;
        f.s=0xa1da43bda3ca47b8d5d128cd958315dd28f819270949e2a93a6ee8339e3254e;
        check(f,bytes4(0));
    }
    function test_AuthenticatorLengthBoundary() public {
        V.Fixture memory f=V.standardPasskeyVector();
        assertEq(f.authenticatorData.length,37);
        check(f,bytes4(0));
        bytes memory shortData=new bytes(36);
        for(uint256 i=0;i<36;++i) shortData[i]=f.authenticatorData[i];
        vm.expectRevert(LoopKeyVerifier.InvalidAuthenticatorData.selector);
        verifier.verifyAssertion(f.challenge,shortData,f.clientDataJSON,f.qx,f.qy,f.r,f.s);
        bytes memory longData=abi.encodePacked(f.authenticatorData,bytes1(0));
        assertEq(longData.length,38);
        vm.expectRevert(LoopKeyVerifier.InvalidAuthenticatorData.selector);
        verifier.verifyAssertion(f.challenge,longData,f.clientDataJSON,f.qx,f.qy,f.r,f.s);
    }
}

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
}

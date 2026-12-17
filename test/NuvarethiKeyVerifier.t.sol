// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {WebAuthnVectors as V} from "./helpers/WebAuthnVectors.sol";
import {NuvarethiKeyVerifier} from "../src/nuvarethikey/NuvarethiKeyVerifier.sol";
import {NuvarethiKeyP256} from "../src/nuvarethikey/NuvarethiKeyP256.sol";
contract NuvarethiKeyVerifierTest is Test {
    NuvarethiKeyVerifier verifier;
    function setUp() public {verifier=new NuvarethiKeyVerifier("nuvarethi.example","https://nuvarethi.example");}
    function check(V.Fixture memory f,bytes4 err) internal {
        bytes32 d=sha256(abi.encodePacked(f.authenticatorData,sha256(bytes(f.clientDataJSON))));
        assertEq(d,f.signedDigest);
        assertTrue(NuvarethiKeyP256.verify(d,f.r,f.s,f.qx,f.qy));
        assertEq(f.shouldAccept,err==bytes4(0));
        if(err!=bytes4(0)) vm.expectRevert(err);
        bool ok=verifier.verifyAssertion(f.challenge,f.authenticatorData,f.clientDataJSON,f.qx,f.qy,f.r,f.s);
        if(err==bytes4(0)) assertTrue(ok);
    }
    function test_standardPasskey() public {check(V.standardPasskeyVector(),bytes4(0));}
    function test_backupEligiblePasskey() public {check(V.backupEligiblePasskeyVector(),bytes4(0));}
    function test_backedUpPasskey() public {check(V.backedUpPasskeyVector(),bytes4(0));}
    function test_wrongOrigin() public {check(V.wrongOriginVector(),NuvarethiKeyVerifier.OriginMismatch.selector);}
    function test_wrongRpId() public {check(V.wrongRpIdVector(),NuvarethiKeyVerifier.RpIdHashMismatch.selector);}
    function test_wrongChallenge() public {check(V.wrongChallengeVector(),NuvarethiKeyVerifier.ChallengeMismatch.selector);}
    function test_duplicateJsonKeys() public {check(V.duplicateJsonKeysVector(),NuvarethiKeyVerifier.InvalidClientData.selector);}
    function test_nestedFieldSubstitution() public {check(V.nestedFieldSubstitutionVector(),NuvarethiKeyVerifier.InvalidClientData.selector);}
    function test_malformedJson() public {check(V.malformedJsonVector(),NuvarethiKeyVerifier.InvalidClientData.selector);}
    function test_paddedBase64UrlChallenge() public {check(V.paddedBase64UrlChallengeVector(),NuvarethiKeyVerifier.ChallengeMismatch.selector);}
    function test_nonCanonicalTrailingBits() public {check(V.nonCanonicalTrailingBitsVector(),NuvarethiKeyVerifier.ChallengeMismatch.selector);}
    function test_missingUp() public {check(V.missingUpVector(),NuvarethiKeyVerifier.UserPresenceRequired.selector);}
    function test_missingUv() public {check(V.missingUvVector(),NuvarethiKeyVerifier.UserVerificationRequired.selector);}
    function test_crossOriginAssertion() public {check(V.crossOriginAssertionVector(),NuvarethiKeyVerifier.UnsupportedCrossOrigin.selector);}
    function test_invalidBackupFlags() public {check(V.invalidBackupFlagsVector(),NuvarethiKeyVerifier.InvalidFlags.selector);}

    function test_ExplicitSameOrigin() public {
        V.Fixture memory f=V.standardPasskeyVector();
        f.clientDataJSON="{\"type\":\"webauthn.get\",\"challenge\":\"9DiyHTN8j8BDVd3m9g_bIO5LtiBSvkqrdgyviQDvfuI\",\"origin\":\"https://nuvarethi.example\",\"crossOrigin\":false}";
        f.signedDigest=0x449bb1ca62c1d113a1173c92aff7ea25c8a02fb42ef7d37d6526fcaabdb15966;
        f.r=0x90f38cc0fbbf1eb7075b95003d4df7933b2b3f538c654a6b1aa4a1d01d15155f;
        f.s=0x22fc361f7274c17527edab3f936341e42d3fcc1e0ef4ba8932bf276c0a32d0a2;
        check(f,bytes4(0));
    }
    function test_AuthenticatorLengthBoundary() public {
        V.Fixture memory f=V.standardPasskeyVector();
        assertEq(f.authenticatorData.length,37);
        check(f,bytes4(0));
        bytes memory shortData=new bytes(36);
        for(uint256 i=0;i<36;++i) shortData[i]=f.authenticatorData[i];
        vm.expectRevert(NuvarethiKeyVerifier.InvalidAuthenticatorData.selector);
        verifier.verifyAssertion(f.challenge,shortData,f.clientDataJSON,f.qx,f.qy,f.r,f.s);
        bytes memory longData=abi.encodePacked(f.authenticatorData,bytes1(0));
        assertEq(longData.length,38);
        vm.expectRevert(NuvarethiKeyVerifier.InvalidAuthenticatorData.selector);
        verifier.verifyAssertion(f.challenge,longData,f.clientDataJSON,f.qx,f.qy,f.r,f.s);
    }
}

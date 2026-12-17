// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {P256} from "../lib/nuvarethikey-crypto/contracts/utils/cryptography/P256.sol";
import {WebAuthnVectors as V} from "./helpers/WebAuthnVectors.sol";
contract NuvarethiKeyP256Test is Test {
    function digest(V.Fixture memory f) internal pure returns(bytes32) {
        return sha256(abi.encodePacked(f.authenticatorData,sha256(bytes(f.clientDataJSON))));
    }
    function verify(V.Fixture memory f) internal view returns(bool) {
        return P256.verifySolidity(digest(f),bytes32(f.r),bytes32(f.s),bytes32(f.qx),bytes32(f.qy));
    }
    function check(V.Fixture memory f) internal view {
        assertEq(digest(f),f.signedDigest);
        assertTrue(P256.isValidPublicKey(bytes32(f.qx),bytes32(f.qy)));
        assertTrue(verify(f));
    }
    function test_standardPasskey() public view {check(V.standardPasskeyVector());}
    function test_backupEligiblePasskey() public view {check(V.backupEligiblePasskeyVector());}
    function test_backedUpPasskey() public view {check(V.backedUpPasskeyVector());}
    function test_wrongOrigin() public view {check(V.wrongOriginVector());}
    function test_wrongRpId() public view {check(V.wrongRpIdVector());}
    function test_wrongChallenge() public view {check(V.wrongChallengeVector());}
    function test_duplicateJsonKeys() public view {check(V.duplicateJsonKeysVector());}
    function test_nestedFieldSubstitution() public view {check(V.nestedFieldSubstitutionVector());}
    function test_malformedJson() public view {check(V.malformedJsonVector());}
    function test_paddedBase64UrlChallenge() public view {check(V.paddedBase64UrlChallengeVector());}
    function test_nonCanonicalTrailingBits() public view {check(V.nonCanonicalTrailingBitsVector());}
    function test_missingUp() public view {check(V.missingUpVector());}
    function test_missingUv() public view {check(V.missingUvVector());}
    function test_crossOriginAssertion() public view {check(V.crossOriginAssertionVector());}
    function test_invalidBackupFlags() public view {check(V.invalidBackupFlagsVector());}
    function test_HighS() public view {assertFalse(verify(V.highS(V.standardPasskeyVector())));}
    function test_MutatedR() public view {V.Fixture memory f=V.standardPasskeyVector();f.r^=1;assertFalse(verify(f));}
    function test_MutatedS() public view {V.Fixture memory f=V.standardPasskeyVector();f.s^=1;assertFalse(verify(f));}
    function test_MutatedCounter() public view {V.Fixture memory f=V.standardPasskeyVector();f.authenticatorData[36]^=bytes1(uint8(1));assertFalse(verify(f));}
    function test_MutatedClientData() public view {V.Fixture memory f=V.standardPasskeyVector();bytes memory b=bytes(f.clientDataJSON);b[0]^=bytes1(uint8(1));f.clientDataJSON=string(b);assertFalse(verify(f));}
    function test_InvalidPublicKey() public view {V.Fixture memory f=V.standardPasskeyVector();f.qx=1;f.qy=2;assertFalse(P256.isValidPublicKey(bytes32(f.qx),bytes32(f.qy)));assertFalse(verify(f));}
}

// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {NuvarethiKeyP256} from "./NuvarethiKeyP256.sol";
import {Base64} from "../../lib/nuvarethikey-crypto/contracts/utils/Base64.sol";

/// @notice Experimental assertion primitive, NOT account authorization.
/// @dev Caller must bind challenge and public key to trusted account state.
/// Supports only extension-free, flat ASCII client data and same-origin UV assertions.
contract NuvarethiKeyVerifier {
    bytes32 public immutable rpIdHash;
    bytes32 public immutable originHash;
    error InvalidAuthenticatorData();
    error RpIdHashMismatch();
    error UserPresenceRequired();
    error UserVerificationRequired();
    error InvalidFlags();
    error InvalidClientData();
    error UnsupportedCrossOrigin();
    error OriginMismatch();
    error ChallengeMismatch();
    error InvalidP256Signature();
    constructor(string memory rpId,string memory origin) {
        require(bytes(rpId).length != 0 && bytes(origin).length != 0);
        rpIdHash=sha256(bytes(rpId));
        originHash=keccak256(bytes(origin));
    }
    function verifyAssertion(bytes32 challenge,bytes calldata auth,string calldata json,uint256 x,uint256 y,uint256 r,uint256 s) external view returns(bool) {
        if(auth.length!=37) revert InvalidAuthenticatorData();
        if(bytes32(auth[0:32])!=rpIdHash) revert RpIdHashMismatch();
        uint8 flags=uint8(auth[32]);
        if(flags&1==0) revert UserPresenceRequired();
        if(flags&4==0) revert UserVerificationRequired();
        if(flags&0xe2!=0 || (flags&16!=0 && flags&8==0)) revert InvalidFlags();
        (bytes32 origin,bytes32 encodedChallenge)=parse(bytes(json));
        if(origin!=originHash) revert OriginMismatch();
        if(encodedChallenge!=keccak256(bytes(Base64.encodeURL(abi.encodePacked(challenge))))) revert ChallengeMismatch();
        if(!NuvarethiKeyP256.verify(sha256(abi.encodePacked(auth,sha256(bytes(json)))),r,s,x,y)) revert InvalidP256Signature();
        return true;
    }
    function ws(bytes memory b,uint256 i) private pure returns(uint256) {
        while(i<b.length && (b[i]==0x20||b[i]==0x09||b[i]==0x0a||b[i]==0x0d)) ++i;
        return i;
    }
    function str(bytes memory b,uint256 i) private pure returns(bytes32 h,uint256 next) {
        if(i>=b.length||b[i]!=0x22) revert InvalidClientData();
        uint256 start=++i;
        while(i<b.length&&b[i]!=0x22) {
            if(b[i]==0x5c||uint8(b[i])<32||uint8(b[i])>126) revert InvalidClientData();
            ++i;
        }
        if(i==b.length) revert InvalidClientData();
        assembly ("memory-safe") { h:=keccak256(add(add(b,32),start),sub(i,start)) }
        next=i+1;
    }
    function parse(bytes memory b) private pure returns(bytes32 origin,bytes32 challenge) {
        if(b.length>1024) revert InvalidClientData();
        uint256 i=ws(b,0);
        if(i>=b.length||b[i]!=0x7b) revert InvalidClientData();
        i=ws(b,i+1);
        uint8 seen;
        while(true) {
            bytes32 key;
            (key,i)=str(b,i);
            i=ws(b,i);
            if(i>=b.length||b[i]!=0x3a) revert InvalidClientData();
            i=ws(b,i+1);
            uint8 bit;
            if(key==keccak256("type")) bit=1;
            else if(key==keccak256("challenge")) bit=2;
            else if(key==keccak256("origin")) bit=4;
            else if(key==keccak256("crossOrigin")) bit=8;
            else revert InvalidClientData();
            if(seen&bit!=0) revert InvalidClientData();
            seen|=bit;
            if(bit==8) {
                if(i+4<=b.length&&b[i]==0x74&&b[i+1]==0x72&&b[i+2]==0x75&&b[i+3]==0x65) revert UnsupportedCrossOrigin();
                if(i+5>b.length||b[i]!=0x66||b[i+1]!=0x61||b[i+2]!=0x6c||b[i+3]!=0x73||b[i+4]!=0x65) revert InvalidClientData();
                i+=5;
            } else {
                bytes32 value;
                (value,i)=str(b,i);
                if(bit==1&&value!=keccak256("webauthn.get")) revert InvalidClientData();
                if(bit==2) challenge=value;
                if(bit==4) origin=value;
            }
            i=ws(b,i);
            if(i>=b.length) revert InvalidClientData();
            if(b[i]==0x7d) {
                if(ws(b,i+1)!=b.length||seen&7!=7) revert InvalidClientData();
                return(origin,challenge);
            }
            if(b[i]!=0x2c) revert InvalidClientData();
            i=ws(b,i+1);
        }
    }
}

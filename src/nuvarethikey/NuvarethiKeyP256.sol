// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {P256} from "../../lib/nuvarethikey-crypto/contracts/utils/cryptography/P256.sol";
library NuvarethiKeyP256 {
    function verify(bytes32 d,uint256 r,uint256 s,uint256 x,uint256 y) internal view returns(bool) {
        return P256.verifySolidity(d,bytes32(r),bytes32(s),bytes32(x),bytes32(y));
    }
    function isValidPublicKey(uint256 x,uint256 y) internal pure returns(bool) {
        return P256.isValidPublicKey(bytes32(x),bytes32(y));
    }
}

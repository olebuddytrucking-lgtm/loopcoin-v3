// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {NuvarethiKeyRegistry as R} from "../src/nuvarethikey/NuvarethiKeyRegistry.sol";
import {NuvarethiKeyAccount as A} from "../src/nuvarethikey/NuvarethiKeyAccount.sol";
import {NuvarethiKeyPolicy as P} from "../src/nuvarethikey/NuvarethiKeyPolicy.sol";
import {NuvarethiKeyVerifier as W} from "../src/nuvarethikey/NuvarethiKeyVerifier.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {NuvarethiLimit as L} from "../src/NuvarethiLimit.sol";
import {NuvarethiVaultV3 as V} from "../src/NuvarethiVaultV3.sol";
import {Base64} from "../lib/nuvarethikey-crypto/contracts/utils/Base64.sol";

// Test-only account impersonation models future authorized credential changes.
// The deployed account does NOT implement an authenticated management or recovery route.
contract Gate7BCredentialLifecycleTest is Test {
    R internal reg;
    NuvarethiToken internal token;
    A[2] internal accounts;
    L[2] internal limits;
    V[2] internal vaults;
    P[2] internal policies;
    A.Enrollment[2] internal enrollments;
    address constant INIT = address(0x1001);
    address constant B = address(0x2002);
    address constant C = address(0x3003);
    address constant OUTSIDER = address(0xBAD);
    uint256 constant N = 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551;
    uint256 constant X1 = 0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296;
    uint256 constant Y1 = 0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5;
    uint256 constant X2 = 0x7cf27b188d034f7e8a52380304b51ac3c08969e277f21b35a60b48fc47669978;
    uint256 constant Y2 = 0x07775510db8ed040293d9ac69f7430dbba7dade63ce982299e04b79d227873d1;
    uint256 constant FIELD = 0xffffffff00000001000000000000000000000000ffffffffffffffffffffffff;
    struct Record { bool known; bool active; uint256 key; }
    mapping(uint256 => mapping(uint256 => Record)) internal model;
    mapping(uint256 => mapping(uint256 => bool)) internal used;
    uint256[2] internal counts;
    uint256[2] internal epochs;
    uint256[2] internal nonces;
    uint256[2] internal paid;

    // Four distinct valid test-only public keys: G, 2G, -G, -2G.
    function key(uint256 k) internal pure returns (uint256 x, uint256 y, uint256 secret) {
        if (k == 1) return (X1, Y1, 1);
        if (k == 2) return (X2, Y2, 2);
        if (k == 3) return (X1, FIELD-Y1, N-1);
        if (k == 4) return (X2, FIELD-Y2, N-2);
        revert("unknown fixture");
    }
    function id(uint256 slot) internal pure returns (bytes32) { return bytes32(slot); }
    function proof(bytes32 challenge, uint256 k) internal returns (A.Assertion memory q) {
        (,,uint256 secret) = key(k);
        q.authenticatorData = abi.encodePacked(sha256("nuvarethi.example"),bytes1(0x05),uint32(1));
        q.clientDataJSON = string.concat('{"type":"webauthn.get","challenge":"',Base64.encodeURL(abi.encodePacked(challenge)),'","origin":"https://nuvarethi.example","crossOrigin":false}');
        (bytes32 rr,bytes32 ss) = vm.signP256(secret,sha256(abi.encodePacked(q.authenticatorData,sha256(bytes(q.clientDataJSON)))));
        q.r=uint256(rr); q.s=uint256(ss);
        if(q.s>N/2) q.s=N-q.s;
    }
    function setUp() public {
        reg=new R(); token=new NuvarethiToken(1000 ether,address(this));token.sealIssuer(address(this));
        for(uint256 j;j<2;j++){
            address predicted=vm.computeCreateAddress(address(this),vm.getNonce(address(this))+3);
            limits[j]=new L(token,predicted,5 ether,10 ether);
            vaults[j]=new V(token,[predicted,B,C]);
            policies[j]=new P(limits[j],vaults[j],reg);
            A.Enrollment memory e=A.Enrollment(INIT,id(1),X1,Y1,j+1,block.timestamp+1 days);
            enrollments[j]=e;
            accounts[j]=new A(reg,policies[j],"nuvarethi.example","https://nuvarethi.example",keccak256(abi.encode(e)),predicted);
            A.Assertion memory q=proof(accounts[j].enrollmentChallenge(),1);
            vm.prank(INIT);accounts[j].enrollInitialCredential(e,q);
            token.mint(address(limits[j]),100 ether);token.mint(address(vaults[j]),100 ether);
            model[j][1]=Record(true,true,1);used[j][1]=true;counts[j]=1;epochs[j]=1;
        }
        assertModel();
    }
    function assertModel() internal view {
        assertEq(token.totalSupply(),400 ether);
        assertEq(token.balanceOf(B),paid[0]+paid[1]);
        for(uint256 j;j<2;j++){
            address a=address(accounts[j]);
            assertTrue(accounts[j].initialized());
            assertEq(reg.activeCredentialCount(a),counts[j]);
            assertGe(counts[j],1);
            assertEq(reg.accountKeyEpoch(a),epochs[j]);assertEq(reg.nonces(a),nonces[j]);
            assertEq(token.balanceOf(address(limits[j])),100 ether-paid[j]);
            assertEq(token.balanceOf(address(vaults[j])),100 ether);
            assertEq(limits[j].spent(),paid[j]);
            assertEq(vaults[j].nonce(),0);
            uint256 count;
            for(uint256 s=1;s<=8;s++){
                Record memory m=model[j][s];
                (bool e,bool live,uint256 x,uint256 y)=reg.getCredential(a,id(s));
                assertEq(e,m.known);assertEq(live,m.active);
                if(m.known){(uint256 ex,uint256 ey,)=key(m.key);assertEq(x,ex);assertEq(y,ey);}
                else {assertEq(x,0);assertEq(y,0);}
                if(m.active) count++;
                assertEq(reg.canAuthorizeAtEpoch(a,id(s),epochs[j]),m.active);
                assertFalse(reg.canAuthorizeAtEpoch(a,id(s),epochs[j]-1));
            }
            assertEq(count,counts[j]);
        }
    }
    // Smaller hashes avoid a single oversized Yul ABI-encoding stack frame.
    function credentialSnapshot(uint256 j) internal view returns(bytes32 h){
        address a=address(accounts[j]);
        h=keccak256(abi.encode(reg.activeCredentialCount(a),reg.accountKeyEpoch(a),reg.nonces(a),
            accounts[j].initialized(),a.balance,token.balanceOf(a)));
        for(uint256 s;s<=8;s++){
            (bool e,bool active,uint256 x,uint256 y)=reg.getCredential(a,id(s));
            h=keccak256(abi.encode(h,e,active,x,y));
        }
    }
    function spendingSnapshot(uint256 j) internal view returns(bytes32){
        L l=limits[j];
        return keccak256(abi.encode(token.balanceOf(address(l)),l.spent(),l.lastPayment(),l.locked()));
    }
    function vaultSnapshot(uint256 j) internal view returns(bytes32){
        V v=vaults[j];
        return keccak256(abi.encode(token.balanceOf(address(v)),v.locked(),v.generation(),v.withdrawalEpoch(),v.nonce()));
    }
    function snapshot() internal view returns(bytes32 h){
        h=keccak256(abi.encode(token.totalSupply(),token.balanceOf(B),token.balanceOf(C),token.balanceOf(OUTSIDER)));
        for(uint256 j;j<2;j++){
            h=keccak256(abi.encode(h,credentialSnapshot(j),spendingSnapshot(j),vaultSnapshot(j)));
        }
    }
    function reject(address caller,address target,bytes memory data,bytes memory expected) internal {
        bytes32 beforeState=snapshot();
        vm.prank(caller);(bool ok,bytes memory result)=target.call(data);
        assertFalse(ok,"unexpected success");assertEq(result,expected,"wrong rejection");
        assertEq(snapshot(),beforeState,"rollback mismatch");assertModel();
    }
    function register(uint256 j,uint256 s,uint256 k) internal {
        (uint256 x,uint256 y,)=key(k);
        vm.prank(address(accounts[j]));reg.registerCredential(id(s),x,y);
        model[j][s]=Record(true,true,k);used[j][k]=true;counts[j]++;epochs[j]++;
        assertModel();
    }
    function replace(uint256 j,uint256 old,uint256 next,uint256 k) internal {
        (uint256 x,uint256 y,)=key(k);
        vm.prank(address(accounts[j]));reg.replaceCredential(id(old),id(next),x,y);
        model[j][old].active=false;model[j][next]=Record(true,true,k);used[j][k]=true;epochs[j]++;
        assertModel();
    }
    function revoke(uint256 j,uint256 s) internal {
        vm.prank(address(accounts[j]));reg.revokeCredential(id(s));
        model[j][s].active=false;counts[j]--;epochs[j]++;assertModel();
    }
    function intent(uint256 j,uint256 s,uint256 amount) internal view returns(A.Intent memory){
        return A.Intent(address(accounts[j]),id(s),address(limits[j]),abi.encodeCall(L.pay,(B,amount)),
            nonces[j],block.timestamp+1 days,P.IntentEpochs(epochs[j],0,0));
    }
    function sign(uint256 j,A.Intent memory i,uint256 k) internal returns(A.Assertion memory){
        (,bytes32 h)=policies[j].classifyAndHash(address(accounts[j]),i.target,i.data,i.epochs);
        return proof(accounts[j].hashIntent(i,h),k);
    }
    function payment(uint256 j,uint256 s) internal {
        A.Intent memory i=intent(j,s,1);
        A.Assertion memory q=sign(j,i,model[j][s].key);
        accounts[j].executeWithPasskey(i,q);nonces[j]++;paid[j]++;
        assertModel();
    }
    function test_RepeatedReplacementAndPermanentKeyReuse() public {
        payment(0,1);
        replace(0,1,2,2);payment(0,2);
        replace(0,2,3,3);payment(0,3);
        replace(0,3,4,4);payment(0,4);
        for(uint256 k=1;k<=3;k++){
            (uint256 x,uint256 y,)=key(k);
            reject(address(accounts[0]),address(reg),abi.encodeCall(R.registerCredential,(id(5),x,y)),
                abi.encodeWithSelector(R.DuplicatePublicKey.selector,x,y));
        }
        assertEq(nonces[0],4);assertEq(counts[0],1);
    }
    function test_IndependentCredentialsAndRevokedAssertion() public {
        register(0,2,2);payment(0,1);payment(0,2);
        A.Intent memory old=intent(0,1,1);A.Assertion memory q=sign(0,old,1);
        revoke(0,1);
        reject(OUTSIDER,address(accounts[0]),abi.encodeCall(A.executeWithPasskey,(old,q)),abi.encodeWithSelector(A.CredentialUnavailable.selector));
        payment(0,2);
    }
    function test_ActiveCredentialStaleEpochAndFreshSignature() public {
        A.Intent memory old=intent(0,1,1);A.Assertion memory q=sign(0,old,1);
        register(0,2,2);
        reject(OUTSIDER,address(accounts[0]),abi.encodeCall(A.executeWithPasskey,(old,q)),abi.encodeWithSelector(P.EpochMismatch.selector));
        payment(0,1);payment(0,2);
    }
    function test_LastCredentialAndInvalidReplacementRollback() public {
        address a=address(accounts[0]);
        reject(a,address(reg),abi.encodeCall(R.revokeCredential,(id(1))),abi.encodeWithSelector(R.LastActiveCredentialProtected.selector));
        reject(a,address(reg),abi.encodeCall(R.replaceCredential,(id(1),id(2),uint256(1),uint256(2))),abi.encodeWithSelector(R.InvalidPublicKey.selector));
        register(0,2,2);
        reject(a,address(reg),abi.encodeCall(R.replaceCredential,(id(1),id(3),X2,Y2)),abi.encodeWithSelector(R.DuplicatePublicKey.selector,X2,Y2));
        revoke(0,1);
        reject(a,address(reg),abi.encodeCall(R.revokeCredential,(id(2))),abi.encodeWithSelector(R.LastActiveCredentialProtected.selector));
        payment(0,2);
    }
    function test_RegistryErrorsAndFailedReplacementDoesNotBurnKey() public {
        address a=address(accounts[0]);
        reject(a,address(reg),abi.encodeCall(R.registerCredential,(bytes32(0),X2,Y2)),abi.encodeWithSelector(R.InvalidCredentialId.selector));
        reject(a,address(reg),abi.encodeCall(R.registerCredential,(id(1),X2,Y2)),abi.encodeWithSelector(R.CredentialAlreadyExists.selector));
        reject(a,address(reg),abi.encodeCall(R.replaceCredential,(id(8),id(2),X2,Y2)),abi.encodeWithSelector(R.CredentialNotFound.selector));
        register(0,2,2);
        revoke(0,1);
        reject(a,address(reg),abi.encodeCall(R.revokeCredential,(id(1))),abi.encodeWithSelector(R.CredentialNotActive.selector));
        (uint256 x,uint256 y,)=key(3);
        reject(a,address(reg),abi.encodeCall(R.replaceCredential,(id(1),id(3),x,y)),abi.encodeWithSelector(R.CredentialNotActive.selector));
        replace(0,2,3,3);
    }
    function test_CrossAccountIsolationAndNonceContinuity() public {
        payment(0,1);payment(1,1);
        register(0,2,2);replace(0,1,3,3);revoke(0,2);
        reject(address(accounts[1]),address(reg),abi.encodeCall(R.revokeCredential,(id(3))),abi.encodeWithSelector(R.CredentialNotFound.selector));
        reject(address(accounts[1]),address(reg),abi.encodeCall(R.consumeNonce,(address(accounts[0]),uint256(1))),abi.encodeWithSelector(R.UnauthorizedNonceCaller.selector));
        reject(address(accounts[0]),address(reg),abi.encodeCall(R.consumeNonce,(address(accounts[0]),uint256(0))),abi.encodeWithSelector(R.InvalidNonce.selector,1,0));
        payment(0,3);payment(1,1);
    }
    function test_AccountPolicyRejectsRegistryManagement() public {
        A.Intent memory i=intent(0,1,1);
        i.target=address(reg);i.data=abi.encodeCall(R.registerCredential,(id(2),X2,Y2));
        // Policy checks the target before signature verification.
        // A genuine assertion is supplied, but this target has no supported action hash.
        A.Assertion memory q=proof(accounts[0].hashIntent(i,bytes32(0)),1);
        reject(OUTSIDER,address(accounts[0]),abi.encodeCall(A.executeWithPasskey,(i,q)),abi.encodeWithSelector(P.InvalidTarget.selector));
        A.Enrollment memory e=enrollments[0];
        q=proof(accounts[0].enrollmentChallenge(),1);
        reject(INIT,address(accounts[0]),abi.encodeCall(A.enrollInitialCredential,(e,q)),abi.encodeWithSelector(A.AlreadyInitialized.selector));
    }
    function test_WrongNonceAndMutatedChallengeRollback() public {
        A.Intent memory i=intent(0,1,1);A.Assertion memory q=sign(0,i,1);
        i.nonce++;
        reject(OUTSIDER,address(accounts[0]),abi.encodeCall(A.executeWithPasskey,(i,q)),abi.encodeWithSelector(A.InvalidNonce.selector));
        i.nonce--;i.data=abi.encodeCall(L.pay,(B,uint256(2)));
        reject(OUTSIDER,address(accounts[0]),abi.encodeCall(A.executeWithPasskey,(i,q)),abi.encodeWithSelector(W.ChallengeMismatch.selector));
        payment(0,1);
    }
    function testFuzz_MultistepCredentialLifecycle(uint256 seed) public {
        // Two accounts, bounded finite fixture pool; successful and rejected transitions.
        for(uint256 step;step<12;step++){
            uint256 z=uint256(keccak256(abi.encode(seed,step)));
            uint256 j=z%2;uint256 action=(z>>8)%4;uint256 s=1+(z>>16)%8;
            uint256 next=1+(z>>24)%8;uint256 k=1+(z>>32)%4;
            address a=address(accounts[j]);(uint256 x,uint256 y,)=key(k);
            if(action==0){
                if(model[j][s].known) reject(a,address(reg),abi.encodeCall(R.registerCredential,(id(s),x,y)),abi.encodeWithSelector(R.CredentialAlreadyExists.selector));
                else if(used[j][k]) reject(a,address(reg),abi.encodeCall(R.registerCredential,(id(s),x,y)),abi.encodeWithSelector(R.DuplicatePublicKey.selector,x,y));
                else register(j,s,k);
            }else if(action==1){
                bytes4 err;
                if(!model[j][s].known)err=R.CredentialNotFound.selector;
                else if(!model[j][s].active)err=R.CredentialNotActive.selector;
                else if(counts[j]==1)err=R.LastActiveCredentialProtected.selector;
                if(err!=bytes4(0))reject(a,address(reg),abi.encodeCall(R.revokeCredential,(id(s))),abi.encodeWithSelector(err));
                else revoke(j,s);
            }else if(action==2){
                bytes memory reason;
                if(s==next)reason=abi.encodeWithSelector(R.InvalidCredentialId.selector);
                else if(model[j][next].known)reason=abi.encodeWithSelector(R.CredentialAlreadyExists.selector);
                else if(used[j][k])reason=abi.encodeWithSelector(R.DuplicatePublicKey.selector,x,y);
                else if(!model[j][s].known)reason=abi.encodeWithSelector(R.CredentialNotFound.selector);
                else if(!model[j][s].active)reason=abi.encodeWithSelector(R.CredentialNotActive.selector);
                if(reason.length!=0)reject(a,address(reg),abi.encodeCall(R.replaceCredential,(id(s),id(next),x,y)),reason);
                else replace(j,s,next,k);
            }else{
                if(model[j][s].active)payment(j,s);
                else{
                    A.Intent memory i=intent(j,s,1);A.Assertion memory q=sign(j,i,1);
                    reject(OUTSIDER,address(accounts[j]),abi.encodeCall(A.executeWithPasskey,(i,q)),abi.encodeWithSelector(A.CredentialUnavailable.selector));
                }
            }
            assertModel();
        }
        // A positive authentication control in each account after the randomized sequence.
        for(uint256 j;j<2;j++)for(uint256 s=1;s<=8;s++)if(model[j][s].active){payment(j,s);break;}
    }
}

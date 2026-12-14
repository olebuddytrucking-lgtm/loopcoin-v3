// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {NuvarethiToken} from "../src/NuvarethiToken.sol";
import {NuvarethiVaultV2} from "../src/NuvarethiVaultV2.sol";
import {NuvarethiLimit} from "../src/NuvarethiLimit.sol";

contract NuvarethiShieldHandler is Test {
    NuvarethiToken public token;
    NuvarethiVaultV2 public vault;
    NuvarethiLimit public limit;
    address constant OWNER = address(0xE11);
    address constant RECIPIENT = address(0xBEEF);
    address[3] public actors = [address(0xA1), address(0xA2), address(0xA3)];
    uint256 public generation;
    bool public locked;
    uint256 public vaultPaid;
    uint256 public limitPaid;
    uint256 public spent;
    uint256 public last;
    uint256 public count;
    struct Model {
        uint8 kind;
        address target;
        address replacement;
        uint256 amount;
        uint256 gen;
        uint256 ready;
        uint8 votes;
        bool closed;
    }
    mapping(uint256 => Model) public model;
    mapping(uint256 => mapping(address => bool)) public voted;

    constructor() {
        token = new NuvarethiToken(10000 ether, address(this));
        // Issuer sealing requires deployed code; initialization occurs after construction.
        vault = new NuvarethiVaultV2(token, actors);
        limit = new NuvarethiLimit(token, OWNER, 5 ether, 10 ether);
    }
    function initialize() external {
        require(!token.issuerSealed());
        token.sealIssuer(address(this));
        token.mint(address(vault), 1000 ether);
        token.mint(address(limit), 1000 ether);
    }
    function propose(uint256 kindSeed, uint256 actorSeed, uint256 amountSeed) external {
        uint8 kind = uint8(kindSeed % 3);
        address actor = actors[actorSeed % 3];
        if ((kind == 0 && locked) || (kind == 2 && !locked)) return;
        uint256 amount = kind == 0 ? bound(amountSeed, 1 ether, 20 ether) : 0;
        address target = kind == 0 ? RECIPIENT : kind == 1 ? actor : address(0);
        address replacement = kind == 1 ? address(uint160(0x10000 + count)) : address(0);
        vm.prank(actor);
        uint256 id;
        if (kind == 0) id = vault.proposeWithdrawal(target, amount);
        else if (kind == 1) id = vault.proposeRotation(target, replacement);
        else id = vault.proposeUnlock();
        assertEq(id, ++count);
        model[id] = Model(kind, target, replacement, amount, generation, 0, 0, false);
    }
    function approve(uint256 seed, uint256 actorSeed) external {
        if (count == 0) return;
        uint256 id = 1 + seed % count;
        Model storage m = model[id];
        address actor = actors[actorSeed % 3];
        bool valid = !m.closed && m.gen == generation && !voted[id][actor] && (m.kind != 0 || !locked);
        if (!valid) vm.expectRevert();
        vm.prank(actor);
        vault.approve(id);
        if (!valid) return;
        voted[id][actor] = true;
        m.votes++;
        if (m.votes == 2) m.ready = vm.getBlockTimestamp() + (m.kind == 0 ? 2 days : m.kind == 1 ? 14 days : 2 days);
    }
    function execute(uint256 seed) external {
        if (count == 0) return;
        uint256 id = 1 + seed % count;
        Model storage m = model[id];
        uint256 nowTs = vm.getBlockTimestamp();
        bool valid = !m.closed && m.gen == generation && m.votes >= 2 && m.ready != 0
            && nowTs >= m.ready && nowTs <= m.ready + 7 days
            && (m.kind != 0 || (!locked && m.amount <= 1000 ether - vaultPaid))
            && (m.kind != 2 || locked);
        if (!valid) vm.expectRevert();
        vault.execute(id);
        if (!valid) return;
        m.closed = true;
        if (m.kind == 0) vaultPaid += m.amount;
        else {
            generation++;
            if (m.kind == 2) locked = false;
            else for (uint256 i; i < 3; i++) {
                if (actors[i] == m.target) actors[i] = m.replacement;
            }
        }
    }
    function cancel(uint256 seed, uint256 actorSeed) external {
        if (count == 0) return;
        uint256 id = 1 + seed % count;
        bool valid = !model[id].closed;
        if (!valid) vm.expectRevert();
        vm.prank(actors[actorSeed % 3]);
        vault.cancel(id);
        if (valid) model[id].closed = true;
    }
    function lock(uint256 seed) external {
        if (locked) return;
        vm.prank(actors[seed % 3]);
        vault.lock();
        locked = true;
        generation++;
    }
    function advance(uint256 delta) external {
        vm.warp(vm.getBlockTimestamp() + bound(delta, 1, 7 days));
    }
    function approachDeadline(uint256 seed, uint256 boundary) external {
        if (count == 0) return;
        uint256 ready = model[1 + seed % count].ready;
        if (ready == 0) return;
        uint256 mode = boundary % 4;
        uint256 next = mode == 0 ? ready - 1 : mode == 1 ? ready : mode == 2 ? ready + 7 days : ready + 7 days + 1;
        if (next >= vm.getBlockTimestamp()) vm.warp(next);
    }
    function pay(uint256 seed) external {
        uint256 amount = bound(seed, 1 ether, 12 ether);
        uint256 nowTs = vm.getBlockTimestamp();
        uint256 base = nowTs >= last + 1 days ? 0 : spent;
        bool valid = amount <= 5 ether && amount <= 10 ether - base && amount <= 1000 ether - limitPaid;
        if (!valid) vm.expectRevert();
        vm.prank(OWNER);
        limit.pay(RECIPIENT, amount);
        if (valid) {
            spent = base + amount;
            last = nowTs;
            limitPaid += amount;
        }
    }
    function unauthorized(uint256 seed) external {
        vm.expectRevert();
        vm.prank(OWNER);
        vault.proposeWithdrawal(RECIPIENT, 1 ether);
        vm.expectRevert();
        vm.prank(actors[seed % 3]);
        limit.pay(RECIPIENT, 1 ether);
    }
    function assertModel() external view {
        assertEq(token.totalSupply(), 2000 ether);
        assertEq(token.balanceOf(address(vault)), 1000 ether - vaultPaid);
        assertEq(token.balanceOf(address(limit)), 1000 ether - limitPaid);
        assertEq(token.balanceOf(RECIPIENT), vaultPaid + limitPaid);
        assertEq(limit.spent(), spent);
        assertEq(limit.lastPayment(), last);
        assertLe(spent, 10 ether);
        assertEq(vault.generation(), generation);
        assertEq(vault.locked(), locked);
        assertEq(vault.nonce(), count);
        for (uint256 i; i < 3; i++) assertEq(vault.signers(i), actors[i]);
        for (uint256 id = 1; id <= count; id++) {
            Model storage m = model[id];
            (NuvarethiVaultV2.Kind k,address t,address r,uint256 a,uint256 g,uint256 ready,uint8 votes,bool closed) = vault.operations(id);
            assertEq(uint256(k), m.kind);
            assertEq(t, m.target);
            assertEq(r, m.replacement);
            assertEq(a, m.amount);
            assertEq(g, m.gen);
            assertEq(ready, m.ready);
            assertEq(votes, m.votes);
            assertEq(closed, m.closed);
        }
    }
}
contract NuvarethiShieldInvariant is StdInvariant, Test {
    NuvarethiShieldHandler internal handler;
    function setUp() public {
        handler = new NuvarethiShieldHandler();
        handler.initialize();
        bytes4[] memory selectors = new bytes4[](9);
        selectors[0] = handler.propose.selector;
        selectors[1] = handler.approve.selector;
        selectors[2] = handler.execute.selector;
        selectors[3] = handler.cancel.selector;
        selectors[4] = handler.lock.selector;
        selectors[5] = handler.advance.selector;
        selectors[6] = handler.approachDeadline.selector;
        selectors[7] = handler.pay.selector;
        selectors[8] = handler.unauthorized.selector;
        targetContract(address(handler));
        targetSelector(FuzzSelector(address(handler), selectors));
    }
    function invariant_CombinedModel() public view {
        handler.assertModel();
    }
}

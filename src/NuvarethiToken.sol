// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
contract NuvarethiToken is ERC20, ERC20Permit, AccessControl {
    bytes32 public constant ISSUER_ROLE = keccak256("ISSUER_ROLE");
    uint256 public immutable cap;
    bool public issuerSealed;
    error IssuerSealed();
    error CapExceeded();
    error ZeroAddress();
    constructor(uint256 hardCap, address admin) ERC20("Nuvarethi", "NUVRTH") ERC20Permit("Nuvarethi") {
        if (admin == address(0)) revert ZeroAddress();
        if (hardCap == 0) revert CapExceeded();
        cap = hardCap;
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
    }
    function sealIssuer(address controller) external onlyRole(DEFAULT_ADMIN_ROLE) {
        if (issuerSealed || controller == address(0) || controller.code.length == 0) revert IssuerSealed();
        _grantRole(ISSUER_ROLE, controller);
        issuerSealed = true;
        _revokeRole(DEFAULT_ADMIN_ROLE, msg.sender);
    }
    function grantRole(bytes32 role, address account) public override {
        if (role == ISSUER_ROLE || role == DEFAULT_ADMIN_ROLE) revert IssuerSealed();
        super.grantRole(role, account);
    }
    function mint(address to, uint256 amount) external onlyRole(ISSUER_ROLE) {
        if (to == address(0)) revert ZeroAddress();
        if (totalSupply() + amount > cap) revert CapExceeded();
        _mint(to, amount);
    }
}

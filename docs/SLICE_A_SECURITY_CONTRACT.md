# Slice A — security contract
Status: design requirements, not implemented or audited.
## Architecture decision
Evaluate reviewed EVM multisig infrastructure against a narrow immutable NUVRTH vault. Do not assume a Safe guard covers module execution, delegatecall, upgrades or configuration changes. Reject any integration that cannot demonstrate complete mediation. No production deployment of the existing fixed-signer prototype.
## Mandatory properties
- Three distinct independent signers; two approvals for protected withdrawals; one lost signer must not prevent authorized replacement.
- Bind approval to exact recipient, amount, account, chain, nonce and policy generation. No arbitrary execution, token approvals, delegatecall or upgrade bypass in dedicated vault.
- Protected withdrawal delay begins only after quorum; expiration; any signer may cancel or lock. Lock invalidates queued actions. Define anti-griefing and recovery liveness explicitly.
  - Prototype note (NuvarethiVaultV3, verified in Gate 6E): any single signer may lock; cancelling one specific request takes two cancel votes. Approvals and cancel votes are accepted only while the request is open: until created + 7 days before quorum, then until ready + 7 days. One second later the request is expired: it can no longer be approved, cancelled or executed, and it cannot move funds.
- Signer replacement and security weakening require quorum and a longer delay (proposed 14 days); no immediate guard removal, threshold reduction, limit increase or delay reduction. Revalidate authority at execution; invalidate stale approvals after policy change.
- Everyday funds isolated from vault; small allowance cannot refill itself or bypass vault delays. No emergency withdrawal bypass.
- Recovery cannot redirect funds; no support, AI or administrator signing authority. Two compromised signers remain a theft risk; two lost signers remain a lockout risk.
- Evaluate passkey verifier and chain compatibility before selection; independent hardware backup, no shared cloud recovery dependency.
## IronNuvarethi acceptance matrix
Test all three signer pairs, every single compromised signer, one lost signer, stale approvals, duplicate approvals, exact delay boundaries, cancellation races, lock/unlock, concurrent requests, signer rotation, policy changes, direct calls, module paths, batches, delegatecall, approvals, upgrade attempts, cross-chain replay, correlated phishing and compromised frontend, guardian griefing and recovery availability.
Require invariant: no protected outflow without exact authorized quorum and elapsed delay; no security weakening before its own delay; no stale request execution after rotation or lock.
## Sequence
A: implement and independently review core policy and recovery. B: passkey UX, simulation, accessible onboarding. C: estate/disaster drills and combined-failure testing. Adversarial testing starts in A and continues throughout.
## Release gates
Document exact dependency versions and trust assumptions; verify all execution paths; run CI and deep tests; independent audit and remediation; synthetic testnet pilot. No claim of absolute safety.

# NuvarethiShield wallet security specification
Experimental; no real funds. Existing NuvarethiVault fixed signers can strand funds.
## Recovery architecture
Prefer independently audited smart-account and recovery modules. Do not implement custom signature cryptography. Separate everyday and vault accounts and credentials. Recovery changes signing authority, not balances; require independent threshold authorization, at least seven days delay for vault recovery, notifications, cancellation, replay protection, and invalidation of pending withdrawals. Guardian collusion and permanent lockout remain risks. No support or AI authority. Test signer replacement, repeated recovery, cancellation, lost devices, compromised guardians, stale requests, cross-chain replay, direct calls and all execution paths.
## Transaction controls
Default deny arbitrary calls in dedicated NUVRTH vault; separate spending account for ordinary payments. Simulate exact transaction and show chain, recipient, amount, permissions and fee. Never claim UI warnings enforce on-chain limits. Restrict session keys and approvals; require explicit authorization for policy changes. Emergency lock must not redirect funds.
## Fraud and privacy
Verified in-app notices, no requests for secrets, independent confirmation for new recipients, opt-in trusted contacts, minimal telemetry. AI advisory only; no signing authority. No guarantee of scam detection.
## Release gates
Select and pin reviewed wallet infrastructure; document trust assumptions, independent audit, recovery usability and accessibility tests, deployment verification, incident response and controlled testnet pilot. No real-value release until gates pass.

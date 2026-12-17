# Nuvarethi v3 — development status

## Earlier verified baseline — December 14, 2026

Development commit: c4afc0c28980bd27c5be9c489771c6637c3b1c6f.

- [Solidity verification (push)](https://github.com/olebuddytrucking-lgtm/nuvarethi-v3/actions/runs/49300404645): success.
- [Solidity verification (pull request)](https://github.com/olebuddytrucking-lgtm/nuvarethi-v3/actions/runs/49300413122): success.
- [Deep security, before the IronNuvarethi rename](https://github.com/olebuddytrucking-lgtm/nuvarethi-v3/actions/runs/49300413103): success.

These results are historical evidence for that commit, not an independent audit or guarantee of safety.

## Informational website

The development branch contains website/index.html and website/app.html. The latter is a simulated demonstration only. The Wrangler configuration points to ./website. Earlier Cloudflare deployment failures are historical; see the December 17 preview build record below. Public launch and physical-device testing remain unverified.

## Remaining gates

Gates 6D (delayed vault unlock), 6E (protected withdrawal execution) and 6F (cross-chain replay) are implemented on this branch: an earlier reported local baseline of 190 passing tests and 2,560,000 invariant calls with 0 reverts across seeds 0x1234, 0x5678, 0x9abc and 0xdef0. GitHub Actions results for the current head are the authoritative CI record. Independent audit, legal review, domain, trademark and provisional NUVRTH ticker clearance, official email and social accounts remain outstanding. Do not accept deposits, sell tokens, connect real wallets or deploy real-value currency.

## Remote Gates 6D–6F verification — December 14, 2026

Commit dc65f8e38ed1ae2a5bc512b47ec76df59e1ad72c passed both standard Solidity runs (49398807844 and 49398821384) and all four IronNuvarethi seed jobs (49398821436). Each job reports 189 passed, 0 failed, 0 skipped. Foundry 1.10.1 reports four campaigns per seed at 1000 runs x 128 depth, totaling 2,048,000 handler calls across four seeds, with zero reported unexpected reverts. The issuance suite explicitly reports both invariant_budget and invariant_supply passing in one grouped campaign. The local 190/2,560,000 figures are reported separately; local Forge version and exact campaign-counting behavior were not independently confirmed. Seed 0x1234 reports concurrentLockCycle 7659, cancelRaceCycle 7604, unlockCycle 7533, expiryCycle 7526, crossChainCycle 7461 and withdrawalCycle 7426 handler invocations, not necessarily completed state transitions. Automated verification is not an audit.

## Proposed Gate 7A

A separate test-only adversarial issuance suite is being introduced. No production contract or dependency changes are included. Gate 7A is pending CI compilation and execution; no passing result is claimed.

## Gate 7A remote verification — December 14, 2026

Commit ab031fc3dc77692bcd9f84f9f125c4c278d8a144 passed all six CI jobs (runs 49404535946, 49404553888, 49404553902), 205 tests per job across 19 suites, including all 16 Gate 7A tests. Four deep seeds reported 2,048,000 invariant calls total and zero unexpected reverts; no failures or skips. Eight compiler warnings were test-only mutability suggestions.

## Proposed Gate 7B

A test-only credential lifecycle suite exercises the registry and actual signed account execution with two independent accounts and a shadow model. Account impersonation in tests simulates future authorized registry management; no authenticated credential-management or recovery route has been implemented. CI results pending. No production changes.

## Historical context

The earlier partial-import status described the initial token and starter tests, with other components pending at that time. That description is not a current inventory. Consult the repository history for implementation details.

## Cloudflare website deployment

Use the existing Workers project `nuvarethi-v3`. In Workers & Pages → nuvarethi-v3 → Settings → Build, check the connected repository is `olebuddytrucking-lgtm/nuvarethi-v3`. Keep production publication locked; use preview-only builds for development validation. Leave the GitHub default branch unchanged.

Run from the repository root with no build command and use a local dry run; do not deploy until publication is authorized. The root `wrangler.jsonc` serves only `website/`. No Solidity build, wallet, secrets in source, or paid services are required. Check the selected commit before starting a fresh build. Retrying an older failed build may reuse the wrong revision.

For a local check, run `npx wrangler deploy --dry-run`, then `npx wrangler dev --local`. Verify preview routes only when authorized and accessible.

- Open `/` and follow the demo link to `/app`. Check that `/app.html` resolves to the same demo and an unknown path returns 404.
- Review an amount, then edit it. Confirmation should disappear. Confirm two simulated payments of 5 and check that further payments are blocked.
- Open Vault, Community and Safety. Record one demo vote, reset, and verify the starting balance and voting controls return.


## Gate 7B CI closeout and proposed Gate 7C

Gate 7B corrective commit 6b197ce1665611eb892b6aa72bf1baf531b77066 passed all six jobs (runs 49443262501, 49443270409, 49443270360): 214 tests per job, 20 suites, 40,000 credential fuzz sequences in deep CI, 2,048,000 deep invariant calls, zero failures/skips/unexpected invariant reverts. Nine compiler warnings remain to review. Authenticated account credential management/recovery is not implemented. Gate 7C adds test-only governance, treasury and reward lifecycle coverage; CI pending. Historical snapshot eligibility and permissionless queue/execute are current design semantics; no governor emergency veto exists. No production changes.

## Gate 7C CI closeout and initial Gate 7D slice

Gate 7C commit 229f83746112b71ed282e8ac7d489d67c92fc802 passed all six jobs (49455420484, 49455427285, 49455426882): 228 tests per job across 21 suites, 40,000 randomized governance/grant runs, 40,000 randomized credential runs, 2,048,000 deep invariant calls, zero failures/skips/invariant reverts. Nine compiler mutability warnings remain. Independent audit and authenticated account-level credential management/recovery are outstanding.

Gate 7D initial test-only slice adds a shared-token fixture and four regressions (7D-01 through 7D-04), targeting 232 tests across 22 suites. The remaining six scenarios are pending. Compilation and execution of this slice are unverified until CI completes; no separate invariant suite or production, dependency, main, spending or currency deployment changes are included.

## Gate 7D intermediate verification and proposed 235-test slice

Commit 9522151329615cb6ce86e29d6ceb46109dda5f95 passed all six jobs (runs 49458657112, 49458667253, 49458667095): 232 tests per job across 22 suites, 2,048,000 deep invariant calls, 131,072 standard invariant calls, 40,000 deep governance and 40,000 deep credential fuzz runs, zero failures/skips/reported invariant reverts. Ten nonblocking test mutability warnings, including the Gate 7D proof helper. The initial four integration tests passed.

The next test-only slice adds scoped/deduplicated attempted identifiers, program and beneficiary accounting snapshots, and three regressions (7D-05 through 7D-07), targeting 235 tests across 22 suites. Compilation and execution remain pending CI; 7D-08 through 7D-10 were held at that historical checkpoint. No separate invariant suite, production, dependency, main, spending or deployment changes; independent audit and authenticated credential recovery remain outstanding.

## December 17, 2026 — current verified remote baseline

Commit `210c1d682523115b6342898d9a8b7159bb716cba`: all six Solidity jobs passed 237 tests across 22 suites, with 0 failures and 0 skipped. [Push verification](https://github.com/olebuddytrucking-lgtm/nuvarethi-v3/actions/runs/50079343657), [PR verification](https://github.com/olebuddytrucking-lgtm/nuvarethi-v3/actions/runs/50079359355), and [four deep seeds](https://github.com/olebuddytrucking-lgtm/nuvarethi-v3/actions/runs/50079359315). Cloudflare preview build also passed; browser functionality is a separate verification requirement. Branch protection is not enabled. Gate 7D-10 remains pending protected integration; 238/238 is not a remote passing result. Independent security audit, legal and ownership checks remain outstanding. No production deployment, real funds, wallet connections, publication or spending is authorized.

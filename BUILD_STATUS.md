# Nuvarethi v3 — development status

## Earlier verified baseline — December 14, 2026

Development commit: c4afc0c28980bd27c5be9c489771c6637c3b1c6f.

- [Solidity verification (push)](https://github.com/olebuddytrucking-lgtm/nuvarethi-v3/actions/runs/49300404645): success.
- [Solidity verification (pull request)](https://github.com/olebuddytrucking-lgtm/nuvarethi-v3/actions/runs/49300413122): success.
- [Deep security, before the IronNuvarethi rename](https://github.com/olebuddytrucking-lgtm/nuvarethi-v3/actions/runs/49300413103): success.

These results are historical evidence for that commit, not an independent audit or guarantee of safety.

## Informational website

The development branch contains website/index.html and website/app.html. The latter is a simulated demonstration only. The Wrangler configuration points to ./website. Cloudflare's last user-shown deployment was from main and failed; publication from the development branch and physical-device testing remain unverified.

## Remaining gates

Gates 6D (delayed vault unlock), 6E (protected withdrawal execution) and 6F (cross-chain replay) are implemented on this branch: 190 passing tests, and a local deep campaign of 2,560,000 invariant calls with 0 reverts across seeds 0x1234, 0x5678, 0x9abc and 0xdef0. GitHub Actions results for the current head are the authoritative CI record. Independent audit, legal review, domain, trademark and proposed NUVA ticker clearance, official email and social accounts remain outstanding. Do not accept deposits, sell tokens, connect real wallets or deploy real-value currency.

## Historical context

The earlier partial-import status described the initial token and starter tests, with other components pending at that time. That description is not a current inventory. Consult the repository history for implementation details.

## Cloudflare website deployment

Use the existing Workers project `nuvarethi-v3`. In Workers & Pages → nuvarethi-v3 → Settings → Build, check the connected repository is `olebuddytrucking-lgtm/nuvarethi-v3`. Set the production **build branch** to `development/v3-verification` and disable builds from other branches for this site. Leave the GitHub default branch unchanged.

Run from the repository root with no build command and deploy with `npx wrangler deploy`. The root `wrangler.jsonc` serves only `website/`. No Solidity build, wallet, secrets in source, or paid services are required. Check the selected commit before starting a fresh build. Retrying an older failed build may reuse the wrong revision.

For a local check, run `npx wrangler deploy --dry-run`, then `npx wrangler dev --local`. Verify the same routes on the assigned public hostname after deployment.

- Open `/` and follow the demo link to `/app`. Check that `/app.html` resolves to the same demo and an unknown path returns 404.
- Review an amount, then edit it. Confirmation should disappear. Confirm two simulated payments of 5 and check that further payments are blocked.
- Open Vault, Community and Safety. Record one demo vote, reset, and verify the starting balance and voting controls return.

# projectfit_server — compute on the owner's own server

Owner-only part of Personal Server Mode (docs/ARCHITECTURE.md §7.2). Runs the
same `packages/analytics` code the app runs, so a result is identical wherever
it was computed. Phase 1 computes workout detection; see
docs/SERVER_MIGRATION.md for the phases that follow.

- `dart test` — synthetic data only.
- `deploy/deploy.sh` — cross-compiles for Linux x64 and installs the
  `projectfit-compute` user service on victus (loopback :8772), mounted at
  `<base>/v1/compute` on both the Funnel path (`/pfs`) and the tailnet port.
- Tokens: the archive server's `~/projectfit-server/tokens.txt` (SHA-256 only).

# Existing Android TV terminal recovery — draft implementation status

This is a **non-deployable foundation only**. Nothing here is wired to the live TV, store admin UI, fixed HTTPS API, or production schema.

## Focused increment

- `ExistingTerminalRecoveryCoordinator` starts an unbound challenge with verifier hash only; it accepts no terminal UUID at start and returns only a short-lived display code.
- It does not save the secret or show recovery as complete until a native transport returns a `TrustedRecoveryApproval` matching challenge ID, verifier hash, an existing-terminal UUID, and challenge expiry.
- `SecretVault` stores the secret only after that native coordinator path and refuses to overwrite an existing local credential.
- Android unit tests cover unbound start, no vault write before approval, mismatched/untrusted response data, expired challenge, cancel, code redaction, and verifier encoding.
- The paired PR #50 SQL additions are test-lab-only draft code under `tv_recovery_lab`; the combined synthetic rollback harness wraps all DDL and fixture writes in one transaction and ends in `ROLLBACK`. Its poll function discloses the selected terminal only after the TV proves the same verifier secret.

## Remaining blockers before install/recovery

1. Implement and review a fixed-HTTPS native transport. It must use an allowlisted origin/CORS policy server-side, validate TLS/response schema, never accept API URLs or proof from WebView/page input, create the challenge with server-side IP rate limits, and poll only for the same challenge and verifier.
2. Implement an authenticated store-admin flow that lists the exact existing active+paired terminals for that store, asks the admin to compare the visible TV code, and atomically approves only a selected terminal with an active matching license. The server write must change only the verifier and preserve terminal/store/license/schedule/seat identity.
3. Validate the SQL contract and race/rate-limit behavior against the isolated test project in a transaction with synthetic rows only, then read-only verify rollback. Do not use live production tables.
4. Wire a native D-pad recovery-only screen into the Android app, show the code/expiry, poll the fixed endpoint, resume the existing schedule only after verified completion, and test on target hardware after explicit approval.

Until all gates pass, this is not an installable recovery build. Do not start ordinary pairing, create a terminal/license, alter the existing production TV, or install an APK.

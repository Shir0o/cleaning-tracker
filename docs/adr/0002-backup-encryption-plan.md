# ADR 0002: Storage and backup encryption remediation plan

- Status: Proposed
- Date: 2026-12-22
- Related: GitHub issue #107, ADR 0001

## Context

Cleaning Tracker currently stores tasks, completion history, notes, and
preferences locally without app-level encryption:

- `DatabaseService` (`lib/database_service.dart`) uses a plain `sqflite`
  database (`cleaning_tracker.db`) inside the app sandbox.
- `SharedPreferences` holds settings and flags in plaintext.
- `DriveService` (`lib/drive_service.dart`) uploads
  `cleaning_tracker_backup.json` to the user's Google Drive as plaintext JSON.

At-rest protection today comes from the operating system sandbox, device
lock-screen security, and the user's Google Account security. The in-app
Privacy Policy (section 02, version 2.1.0) discloses this plaintext scope. Under
Cal. Civ. Code § 1798.150 and CCPA/CPRA reasonable-security expectations, we
need a concrete path to reduce this exposure without breaking local-first
operation or existing backups.

## Decision

Ship encryption in two independent phases, each gated on explicit review. Do
not add runtime encryption dependencies or change the backup file format until
Phase 1 or Phase 2 is individually approved.

## Phase 1: Client-side encrypted Drive backups

**Threat addressed:** Plaintext backup JSON at rest in Google Drive (for
example, account compromise read access or a shared/compromised Drive session).

**Approach:**

1. Add an authenticated encryption layer (e.g. AES-256-GCM via a maintained
   Dart package such as `cryptography`) over the serialized backup payload.
2. Derive the key from a user-supplied backup passphrase using a memory-hard KDF
   (Argon2id or PBKDF2-HMAC-SHA256 with a per-backup random salt and high
   iteration count), or use a randomly generated recovery key stored by the user.
   Never derive the key from the Google account or store the passphrase/key in
   Drive or SharedPreferences.
3. Write a versioned envelope, for example:
   `{"format":2,"alg":"AES-256-GCM","kdf":"argon2id","salt":"...","nonce":"...","ciphertext":"..."}`.
4. On backup, encrypt first and upload only the envelope. On restore, detect
   format version, prompt for the passphrase/recovery key, decrypt, and validate
   the payload before touching local data. Keep format-1 plaintext restore
   supported for a deprecation window.
5. Surface passphrase setup and loss warnings in the Backup card before enabling
   encrypted sync; losing the key means the backup cannot be recovered.
6. Update the Privacy Policy to describe the encrypted backup format and confirm
   that the app still has no server-side key escrow.

**Acceptance criteria:**

- Backup uploads contain no plaintext task, note, or history strings.
- Restore round-trips tasks and settings across app restarts and legacy
  format-1 backups.
- Wrong passphrase/corrupt ciphertext fails closed with a recoverable error and
  does not modify local data.
- Unit tests cover envelope serialization, key derivation parameters, tamper
  detection, and legacy restore.
- Privacy Policy and Backup card copy are updated.

**Rollback:** Disable encrypted backups with a feature flag/remote config or
revert to format-1 uploads; local data is never encrypted by Phase 1, so no
local migration rollback is required.

## Phase 2: Local SQLite encryption with SQLCipher

**Threat addressed:** Plaintext `cleaning_tracker.db` and preferences on a
compromised or forensic-access device outside the OS lock boundary.

**Approach:**

1. Replace `sqflite` with `sqflite_sqlcipher` (or an equivalent maintained
   SQLCipher binding) and open the database with a key on first run.
2. Generate a random 256-bit database key on-device and store it in platform
   secure storage (`flutter_secure_storage` backed by Android Keystore / iOS
   Keychain). Do not log or back up the key in `SharedPreferences` or Drive.
3. Add an explicit database migration: on first launch after upgrade, create an
   encrypted database, copy existing tables/indexes, verify row counts, then
   swap files atomically and delete the plaintext database. Keep a
   retry/rollback path that retains the plaintext file until verification and
   app restart succeed.
4. Audit export/restore and backup paths to ensure the DB key is never included
   in Drive backups; encrypted Drive backups remain user-exportable and
   restorable.
5. Evaluate the iOS/Android platform constraints (Keychain/Keystore availability,
   backup exclusion, background access) and confirm release build size impact
   before rollout.
6. Update the Privacy Policy section 02 to state that the local database is
   encrypted at rest once shipped.

**Acceptance criteria:**

- The on-disk `cleaning_tracker.db` cannot be opened without the key.
- Upgrade migration preserves all tasks, completions, and snooze data and is
  idempotent on retry.
- Key loss/corruption surfaces a clear recovery path (restore from backup /
  reset) rather than a crash loop.
- Tests cover migration, key storage boundary, and backup/restore with an
  encrypted local DB.
- Privacy Policy copy is updated.

**Rollback:** Keep the plaintext database file until migration verification
completes; a failed migration falls back to the plaintext DB and disables the
encryption flag.

## Interim mitigations (already in place)

- App-private OS sandbox and device lock-screen security protect local files.
- Android system auto-backup is disabled (`android:allowBackup="false"`).
- iOS backup behavior is disclosed in the Privacy Policy.
- Drive sync is opt-in and uses only the `drive.file` scope.
- The in-app Backup card shows a Notice at Collection before Google Sign-In.

## Out of scope

- Implementing Phase 1 or Phase 2 runtime changes in this issue.
- Key escrow or server-side key recovery.
- Encrypting non-sensitive static assets or bundled fonts.

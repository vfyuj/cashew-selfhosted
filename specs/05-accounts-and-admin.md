# Accounts and instance administration

A new user must reach an authenticated, loaded ledger before opening financial screens. The server uses the same entry point for a new installation and an existing family. Account setup, permission to administer the instance and access to a particular dataset are separate decisions.

## Bootstrap and sign-in

1. The [app gate](../app/lib/main.dart) tries the saved session. Without a usable session the [setup wizard](../app/lib/pages/serverSetupWizardPage.dart) asks for a server. Web initially probes its own origin and offers an advanced URL field. Native starts with the server address.
2. Public `GET /auth/setup-state` reports whether the instance has any users. A failed probe allows retry or a different URL. There is no bypass to a local budget.
3. With zero users, `POST /auth/setup` creates the administrator and returns a session. The server checks the user count and inserts in one transaction. Once an account exists, another setup attempt gets `409`. Keep the instance private until the owner completes setup because the first visitor could claim it.
4. An existing instance offers sign-in. After either flow the app calls `connectLedger()`. A ready snapshot opens the application. The initial connection marks onboarding complete and handles a new household as described in [01](01-online-ledger.md#first-connection). Old onboarding flags alone cannot open the app.

The account page holds the profile, password, logout and administrator controls. Use **Settings → Backups, Import & Export** for household recovery.

## Provisioning and membership

The admin-only **Account → Manage users** page lists every account on the instance. Administrators can add accounts, reset passwords, change administrator roles and delete other accounts; adding an account is done with **Add user**. The server returns a temporary password once. The administrator chooses whether the new account joins the creator's household with `shareHousehold`. By default the account gets a separate dataset. There is no merge action for two existing households.

The server checks the role on each administrator request. Promoting or demoting someone does not move financial records. Administration alone grants no access to another dataset's ledger, receipts, profile or backup files. See [shared data](06-shared-household-data.md).

The last administrator cannot be demoted or deleted. Administrators cannot delete their own account. Deleting a user removes their sessions, preference rows, membership and server backup folder. Other members keep the ledger and attachments. Removing the last member also deletes the dataset, its dependent rows, its attachments and any legacy sync folder. Separate archives and external WebDAV storage have their own lifecycle.

## Sessions and passwords

- The server uses opaque, revocable sessions. The client stores session state in device preferences. A saved token still needs server validation.
- Changing one's password requires the current password, revokes all existing sessions and issues a new session to the caller. A wrong current password returns `422`. A missing or expired session returns `401`.
- An administrator reset revokes the affected user's sessions. There is no email recovery flow. Operator recovery is documented in the [authentication reference](../docs/server/auth.md).
- Preserve the credential form's autofill groups and unique hints. Offer saving only after successful submission. Browser and extension behavior varies, so test autofill separately on each platform.

## Acceptance

- [x] [API tests](../server/test/api_test.dart) cover first setup, repeated setup, role checks, last-admin protection, password changes, household creation and deletion.
- [x] [Client integration tests](../app/test/online_session_test.dart) sign in two users, reconnect and verify account-specific settings.
- [ ] Verify native address entry, Web retry, password-manager behavior and wide-screen navigation on deployed clients. Confirm a failed connection never opens financial screens.

The [original account spec](https://github.com/vfyuj/cashew-selfhosted/blob/f5b20e83b3c4b6665389f232c940b7a3ace1d6b6/specs/05-accounts-and-admin.md) preserves the browser autofill observations and prior design trade-offs. The [earlier onboarding design](backlog/BL-002-onboarding-create-main-account.md) records the retired local setup flow.

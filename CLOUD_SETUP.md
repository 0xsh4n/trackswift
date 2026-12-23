# TrackSwift SaaS setup

TrackSwift uses one shared Supabase project for multiple organizations. Each organization has a unique handle, such as `acme_team`. The database scopes records and permissions to the signed-in user's organization. Each account belongs to one organization.

## Deploy the upgrade

Apply the new migration and redeploy the invite function to your existing Supabase project through your configured GitHub integration, or run

~~~powershell
supabase link --project-ref YOUR_PROJECT_REF
supabase db push
supabase functions deploy invite --no-verify-jwt
~~~

The migration preserves the original company's data and assigns it a generated legacy handle. Back up the database before upgrading. Do not edit an already-applied migration.

## Configure Auth

In the Supabase dashboard, enable new user signups and email confirmation. Keep email/password authentication enabled. Configure custom SMTP for production email delivery.

### Email delivery troubleshooting

Resend's `onboarding@resend.dev` sender only delivers to the Resend account email. A different signup address can produce a Supabase HTTP 500 with an SMTP 550 rejection in Auth logs. For production, verify a domain in Resend and set the sender to an address on that domain in Supabase SMTP settings.

For limited testing without a domain, use the Resend account email as the signup address. Alternatively, a Gmail account with an app password can be used as a temporary SMTP sender if Google permits app passwords for that account. Use `smtp.gmail.com`, port `465`, the full Gmail address as both username and sender, and the Google app password as the SMTP password. Store the password only in the dashboard. Gmail has sending limits and is unsuitable for production transactional email.

Supabase supports the Mumbai region (`ap-south-1`). A project's region cannot be changed in place. Moving requires a new project and migration. Region changes and proxies do not resolve SMTP sender restrictions.

Under Authentication → URL Configuration, add `trackswift://auth/confirm` to the redirect allow list. The Android app uses PKCE, so open the signup link on the device that started signup. If the session cannot be restored after email verification, sign in with the account password.

Under Authentication email templates, set the subjects and paste the corresponding HTML files from this repository.

| Template | File | Subject |
|---|---|---|
| Confirm signup | supabase/templates/confirmation.html | Confirm your TrackSwift account |
| Invite user | supabase/templates/invite.html | Your TrackSwift invitation |
| Reset password | supabase/templates/recovery.html | Reset your TrackSwift password |

Copy the latest Confirm signup template into the dashboard. Its `{{ .ConfirmationURL }}` link verifies the email with Supabase and returns to TrackSwift. The app collects organization details after sign-in. Copy the invite and reset templates as well. Disable email link tracking. The optional code entry screen remains available for older invitation and reset emails. Test signup and login on Android. Dashboard settings may need to be updated manually after deploying migrations.

## User flow

1. A new owner selects Create an account and enters their email and password.
2. They open the verification link on the Android device used to sign up. In TrackSwift they enter their organization name, Company ID and username. The app suggests a unique Company ID such as @acme_team and checks availability.
3. They configure currency and time zone in Settings and invite staff from Team.
4. Invited users open the email, choose a username and password, and join the inviting organization.

Sign-in currently uses email and password. Company IDs are globally unique and case-insensitive through lowercase normalization. Display names can repeat. Usernames are unique within an organization. An existing Supabase Auth account cannot be re-invited through the current invitation endpoint. Each account can belong to one organization.

## Build Android

Use the project URL and publishable key in the GitHub Actions variables or pass them to Flutter locally.

~~~powershell
flutter pub get
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
~~~

See DEVELOPMENT.md for signing and the README for the app guide. Never include a service-role key in the app.

## Security and operations

Tenant isolation is enforced by database row-level security and permission-checked functions. Test with two real organizations before launch. Configure Auth rate limits and abuse protection, monitor signup activity, and back up data and Auth identities. Custom URL schemes can be claimed by other apps. For a hardened deployment, use verified Android App Links with a domain you control.


## Local test account

The local seed creates a confirmed test owner and two sample catalog items.

| Field | Value |
|---|---|
| Email | owner@trackswift.test |
| Password | TrackSwiftTest123! |
| Company ID | trackswift_test |
| Username | test_owner |

With Docker and the Supabase CLI running, start the local stack from the project root.

~~~powershell
supabase start
supabase status -o env
~~~

Use the local public or anon key from the status output. For an Android emulator, run a debug build with

~~~powershell
flutter run --dart-define=ALLOW_LOCAL_SUPABASE=true --dart-define=SUPABASE_URL=http://10.0.2.2:54321 --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_LOCAL_ANON_KEY
~~~

For a USB-connected phone, run `adb reverse tcp:54321 tcp:54321` and use `http://127.0.0.1:54321` as the URL. The local HTTP option is restricted to debug builds.

To recreate the local database and reapply the seed, run `supabase db reset`. This deletes local database changes. Never use a linked reset or `db push --include-seed` on production. The test credentials are public and must never be used in a hosted project.

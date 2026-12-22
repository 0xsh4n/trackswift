# Cloud setup

## Architecture

Create one Supabase project per client. Each project has its own database, Auth users and API keys. The Android build points to one project using Dart defines. The same source can produce a build for each client. Builds currently share an Android application ID, so two client builds cannot be installed side by side on one device.

The owner manages invitations and access. Owners have full access. Managers and staff receive the permissions selected by the owner. The database enforces permissions through row-level security and checked functions. Sales use server prices and a request ID to prevent duplicate submissions. A pending sale is stored on the device for retry after a connection failure.

## Create a client workspace

1. Create a Supabase project in the client's preferred region. Keep the database password in a password manager. Use a separate project for development. Free plans have usage limits and may pause inactive projects. Check the current plan limits before committing to a client service level.
2. Install the Supabase CLI and sign in. From this repository run the following commands, replacing the project reference.

~~~powershell
supabase login
supabase link --project-ref YOUR_PROJECT_REF
supabase db push
supabase functions deploy invite --no-verify-jwt
~~~

The invite function validates the bearer token with Supabase Auth and checks owner permission through the database before sending email. The service-role key stays inside the Edge Function.

3. In the Supabase dashboard, disable public signups. Configure Auth email delivery with a suitable SMTP provider and verified sending domain. Copy the contents of supabase/templates/invite.html and recovery.html into the corresponding Auth email templates. The templates use token-hash links that open the Android app. Verify email delivery and deep links on a real device. Built-in email delivery has restrictions and is unsuitable for reliable client invitations. Free SMTP tiers have limits.
4. Create the first owner in Authentication > Users using a confirmed email and a strong password. Obtain that user's UUID. In the SQL editor, insert the workspace and owner once. Replace all example values, including the UUID, before running.

~~~sql
insert into public.company (name, currency, timezone, day_start)
values ('Example Company', 'USD', 'UTC', 0);

insert into public.members (user_id, email, role)
values ('10000000-0000-4000-8000-000000000001', 'owner@example.com', 'owner');
~~~

The UUID must match the actual Auth user. Use an IANA time zone and a three-letter currency code. Day start is minutes after midnight. Amounts use integer hundredths of the selected currency.

5. Build and install the app using the project's URL and publishable key from the dashboard. A legacy anon key is also supported. Never put a service-role or secret key in the app.

~~~powershell
flutter pub get
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
~~~

6. Sign in as the owner. Add catalog items and bundles in Items, then invite staff or owners from Team. Invitees install the same client build, open their email link and set a password. Permissions can be changed or suspended in Team. An account that already exists in Auth may require an administrator to resolve the pending invitation and deliver a sign-in or password-reset link.

## Android delivery

In GitHub, configure the production environment with variables SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY. Add secrets ANDROID_KEYSTORE_BASE64, ANDROID_STORE_PASSWORD, ANDROID_KEY_PASSWORD and ANDROID_KEY_ALIAS. Keep the release keystore and passwords backed up privately. The workflow in .github/workflows/android.yml builds signed APK and AAB artifacts on tags beginning with v after checks pass.

For multiple clients, configure the production environment for the intended client before tagging and retain a record of the build and project reference. A single workflow environment currently builds one client at a time. Use separate application IDs if side-by-side installation is needed.

## Operations and security

- Test owner bootstrap, invitation, password reset, permissions, price changes, duplicate retries, closing and exports against the actual hosted project before delivery.
- Use HTTPS and keep database passwords and service-role keys private. The app contains only the public project key. Custom URL schemes can be claimed by other apps. For a hardened production deployment, configure verified Android App Links with a domain you control and update the email templates and intent filters together.
- Review Supabase usage, Auth logs and audit records. Make regular backups and test restoration. A public-schema dump alone does not restore Auth identities. Plan recovery of Auth users and their UUIDs alongside business data.
- Cloud mode requires a connection for normal operations. Pending sales can be retried, but there is no general offline synchronization queue.
- Existing offline records are not automatically imported into a cloud project. Export and retain a backup before replacing or uninstalling an older app.

## Local database checks

With Docker running and the Supabase CLI installed, run

~~~powershell
supabase start
supabase test db
supabase stop
~~~

The tests run against the local database. No hosted project is needed.

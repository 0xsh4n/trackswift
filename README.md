# TrackSwift

TrackSwift is an Android sales and expense workspace for multiple organizations. Owners can create organizations, invite staff and assign permissions. Each organization has a catalog, sales, expenses, cash closing, reports and audit history.

## Setup

See [Cloud setup](CLOUD_SETUP.md) for Supabase deployment, signup and email templates. See [Development guide](DEVELOPMENT.md) for Windows, Flutter and Android signing.

The GitHub Actions workflow tests the app and database. Version tags beginning with v build signed APK and AAB artifacts once the signing secrets and Supabase variables are configured.

## Staff

1. Sign in with your email and password after accepting your invitation.
2. Tap an item to add one or use plus and minus to adjust quantities.
3. Check the total, select payment and save. Review Today or record expenses if permitted.

## Owners

1. Create an organization and confirm your email.
2. Set the currency, time zone and day start in Settings.
3. Add singles and bundles in Items, then invite staff from Team.
4. Close the cash drawer in Close day. Review Reports and share PDF or CSV files.

Keep signing keys, database passwords and service-role keys out of source control.

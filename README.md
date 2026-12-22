# TrackSwift

TrackSwift is a Flutter sales and expense workspace for Android. Each client gets a separate Supabase project. The app supports invite-only access, configurable permissions, a reusable item and bundle catalog, quantity-based sales, expenses, cash closing, reports and PDF/CSV sharing.

## Run locally

See [Development guide](DEVELOPMENT.md) for Flutter and Android setup and [Cloud setup](CLOUD_SETUP.md) for creating a client workspace and running a configured build.

The default build requires a Supabase project URL and publishable key. Without them it displays a configuration message. The previous offline ledger remains available with the LOCAL_MODE Dart define described in the development guide.

## Delivery

GitHub Actions checks Flutter and database tests and builds a debug APK. Version tags build signed Android APK and AAB artifacts after the production environment is configured. See [Cloud setup](CLOUD_SETUP.md) for signing, deployment and operational steps.

Never commit service-role keys, database passwords, signing keys or client records.

## Using the app

### Staff
1. Open your invitation email and set your password in TrackSwift.
2. Tap an item to add one, or use plus and minus to adjust quantities. Check the total, select payment and save.
3. Review Today and record expenses if your owner granted access. A reason is required to void an entry.

### Owners
1. Set the company currency, time zone and day start in Settings.
2. Add singles and bundles in Items. Each bundle has its own price and component quantities.
3. Invite people in Team and choose their permissions. Suspend access there when needed.
4. Count cash in Close day. Review reports and share PDF or CSV files. Use Audit to review changes.

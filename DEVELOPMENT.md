# Development guide

Run commands from the folder containing pubspec.yaml. The default app uses a configured Supabase project. See [Cloud setup](CLOUD_SETUP.md) for the project URL, public key and deployment steps.

## Windows and Android

Install Flutter stable, Android Studio with Android SDK and command-line tools, and JDK 17. If the Flutter SDK is in the project flutter folder, use it directly.

~~~powershell
.\flutter\bin\flutter.bat --version
$env:Path = "$((Resolve-Path .\flutter\bin).Path);$env:Path"
flutter doctor -v
flutter doctor --android-licenses
flutter pub get
~~~

If the SDK is elsewhere, add its bin directory to PATH. If needed, point Flutter to the Android SDK.

~~~powershell
flutter config --android-sdk "$env:LOCALAPPDATA\Android\Sdk"
~~~

Enable USB debugging on an Android 8 or newer phone, connect it and approve the prompt.

~~~powershell
flutter devices
flutter run -d DEVICE_ID --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
~~~

Replace the placeholders. Press r for hot reload and q to quit.

## Checks

~~~powershell
flutter analyze
flutter test
~~~

## Release signing

Create a private release keystore with the JDK keytool.

~~~powershell
keytool -genkeypair -v -keystore C:\private\trackswift-release.jks -alias trackswift -keyalg RSA -keysize 2048 -validity 10000
~~~

Copy android/key.properties.example to android/key.properties and enter the keystore path, alias and passwords. Back up the keystore and passwords securely. Keep them out of source control. Updates require the same signing key.

~~~powershell
flutter build apk --release --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
~~~

The APK is in build/app/outputs/flutter-apk/app-release.apk. Copy it to the phone and allow installation from the file manager when prompted. An existing app signed with a different key cannot be updated with this APK. Back up its data before uninstalling it.

## Legacy offline mode

~~~powershell
flutter run --dart-define=LOCAL_MODE=true
~~~

The original offline ledger keeps its records and PINs on the device. Cloud mode does not automatically import them.

## GitHub signing troubleshooting

The release workflow validates the keystore and private-key password before installing Flutter. Set these GitHub Actions secrets from the same keystore.

- ANDROID_KEYSTORE_BASE64 contains the Base64 of the original keystore.
- ANDROID_STORE_PASSWORD opens the keystore.
- ANDROID_KEY_ALIAS is the alias of its private-key entry.
- ANDROID_KEY_PASSWORD unlocks that private key. For most PKCS12 keystores it matches the store password.

To check the original key locally, run keytool interactively and enter passwords when prompted.

~~~powershell
keytool -list -keystore C:\TrackSwiftKeys\trackswift.jks
keytool -certreq -keystore C:\TrackSwiftKeys\trackswift.jks -alias trackswift -file "$env:TEMP\trackswift-check.csr"
~~~

Replace the path and alias with the actual values. Re-encode the same keystore to update the GitHub secret if needed. Keep the original signing key for updates to an installed app. Environment secrets named production take precedence over repository secrets with the same names.

## Publishing an Android release

Commit and push the workflow and app changes to main first. Then create and push a new version tag, for example

~~~powershell
git tag v2.1.0
git push origin v2.1.0
~~~

The Android workflow runs its checks, builds the signed APK and AAB, and attaches both to the GitHub Release for the tag. Find them under the repository's Releases → Assets. The workflow also retains a downloadable Actions artifact for 14 days.

To rebuild an existing tag, open Actions → Android → Run workflow on main and enter the existing tag in **release_tag**. This builds the code at that tag and replaces same-named release assets. Leaving the field empty runs checks only.

Configure the `production` environment with `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` as variables or secrets, plus the four Android signing secrets described above. If the environment requires approval, approve the release job before it can build.

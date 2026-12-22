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

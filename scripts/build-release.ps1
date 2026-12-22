$ErrorActionPreference = 'Stop'
# Run from the project root with Flutter on PATH.
flutter build apk --release --obfuscate --split-debug-info=.symbols
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

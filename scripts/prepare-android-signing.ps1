param(
    [Parameter(Mandatory = $true)]
    [string]$KeystorePath,
    [string]$Alias = 'trackswift',
    [string]$PasswordFile,
    [switch]$SeparateKeyPassword,
    [switch]$ValidateOnly
)

$ErrorActionPreference = 'Stop'
$keytoolPath = 'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe'
if (-not (Test-Path -LiteralPath $keytoolPath)) {
    $keytoolPath = (Get-Command keytool -ErrorAction Stop).Source
}
$keystore = (Resolve-Path -LiteralPath $KeystorePath).Path
$storeSecure = $null
$keySecure = $null
$clipboardUsed = $false

function Test-TrackSwiftKeytool {
    param([string[]]$Arguments)
    $ErrorActionPreference = 'Continue'
    & $keytoolPath @Arguments 2>$null | Out-Null
    return ($LASTEXITCODE -eq 0)
}

try {
    if ($PasswordFile) {
        $protectedPassword = (Get-Content -Raw -LiteralPath $PasswordFile).Trim()
        $storeSecure = ConvertTo-SecureString $protectedPassword
    } else {
        $storeSecure = Read-Host 'Keystore password' -AsSecureString
    }
    if ($SeparateKeyPassword) {
        $keySecure = Read-Host 'Private-key password' -AsSecureString
    } else {
        $keySecure = $storeSecure
    }

    $env:TRACKSWIFT_HELPER_STOREPASS = [System.Net.NetworkCredential]::new('', $storeSecure).Password
    $env:TRACKSWIFT_HELPER_KEYPASS = [System.Net.NetworkCredential]::new('', $keySecure).Password
    if (-not (Test-TrackSwiftKeytool @('-list', '-keystore', $keystore, '-storepass:env', 'TRACKSWIFT_HELPER_STOREPASS', '-alias', $Alias))) {
        throw 'Cannot open the keystore or find the alias.'
    }
    if (-not (Test-TrackSwiftKeytool @('-certreq', '-keystore', $keystore, '-storepass:env', 'TRACKSWIFT_HELPER_STOREPASS', '-keypass:env', 'TRACKSWIFT_HELPER_KEYPASS', '-alias', $Alias))) {
        throw 'Cannot unlock the private key. Try -SeparateKeyPassword.'
    }
    Write-Host 'Keystore and private key validated.'
    if ($ValidateOnly) { return }

    Write-Host 'Open GitHub → Settings → Environments → production → Add secret.'
    Write-Host 'Each value will be copied to the clipboard. Paste it into the matching secret, then press Enter here.'
    Write-Host 'Disable clipboard history and sync first if they are enabled.'
    $values = @(
        @{ Name = 'ANDROID_KEYSTORE_BASE64'; Value = [Convert]::ToBase64String([IO.File]::ReadAllBytes($keystore)) },
        @{ Name = 'ANDROID_STORE_PASSWORD'; Value = $env:TRACKSWIFT_HELPER_STOREPASS },
        @{ Name = 'ANDROID_KEY_ALIAS'; Value = $Alias },
        @{ Name = 'ANDROID_KEY_PASSWORD'; Value = $env:TRACKSWIFT_HELPER_KEYPASS }
    )
    foreach ($entry in $values) {
        Set-Clipboard -Value $entry.Value
        $clipboardUsed = $true
        Read-Host "Copied $($entry.Name). Paste and save it in GitHub, then press Enter" | Out-Null
    }
} finally {
    if ($clipboardUsed) { Set-Clipboard -Value ' ' }
    Remove-Item Env:TRACKSWIFT_HELPER_STOREPASS, Env:TRACKSWIFT_HELPER_KEYPASS -ErrorAction SilentlyContinue
    if ($keySecure -and $keySecure -ne $storeSecure) { $keySecure.Dispose() }
    if ($storeSecure) { $storeSecure.Dispose() }
    $values = $null
    $entry = $null
}

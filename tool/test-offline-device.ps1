param(
    [string]$DeviceId = 'emulator-5554',
    [string]$ApiUrl = 'http://10.0.2.2:8080',
    [string]$HostApiUrl = 'http://127.0.0.1:8080',
    [string]$ExpectedAvd = 'Hedrion_Test',
    [string]$Adb = 'adb',
    [switch]$WithConflict
)

$ErrorActionPreference = 'Stop'
if ($DeviceId -notmatch '^emulator-\d+$') {
    throw 'This script changes networking only on an explicitly named test emulator.'
}
$avdResponse = @(& $Adb -s $DeviceId emu avd name)
$avdExitCode = $LASTEXITCODE
$avdName = ($avdResponse | Select-Object -First 1).Trim()
if ($avdExitCode -ne 0 -or $avdName -ne $ExpectedAvd) {
    throw "Expected test AVD $ExpectedAvd; found $avdName."
}
$repoRoot = Split-Path -Parent $PSScriptRoot
$stamp = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$testEmail = "offline-$stamp@example.test"
$testPassword = 'Device-test-' + [Guid]::NewGuid().ToString('N')
$networkDisabled = $false
$testAssetId = ''

$package = 'rs.hedrion.hedrion_mobile'
function Invoke-Phase([string]$Phase) {
    $route = "/$Phase"
    if ($testAssetId) { $route += "/$testAssetId" }
    $deadline = [DateTime]::UtcNow.AddMinutes(5)
    $attempts = 0
    & $Adb -s $DeviceId shell am force-stop $package
    do {
        # Some emulators need a second launch if Android times out starting
        # the process. Never relaunch a running phase or reinstall the APK.
        $result = & $Adb -s $DeviceId shell "run-as $package cat files/kt3-result-$stamp 2>/dev/null"
        if ($result -like "OK $Phase *") {
            Write-Output $result
            & $Adb -s $DeviceId shell am force-stop $package
            return
        }
        if ($result -like 'ERROR *') { throw $result }
        $running = & $Adb -s $DeviceId shell pidof $package
        if (-not $running) {
            if (++$attempts -gt 3) { throw "Android could not start $Phase." }
            & $Adb -s $DeviceId shell am start -n "$package/.MainActivity" --es route $route --ez enable-impeller false
            if ($LASTEXITCODE -ne 0) { throw "Failed to launch $Phase." }
        }
        Start-Sleep -Seconds 3
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "Device test timed out in $Phase."
}

Push-Location (Join-Path $repoRoot 'apps/mobile')
try {
    $abi = (& $Adb -s $DeviceId shell getprop ro.product.cpu.abi).Trim()
    $platform = switch ($abi) {
        'x86_64' { 'android-x64' }
        'arm64-v8a' { 'android-arm64' }
        'armeabi-v7a' { 'android-arm' }
        default { throw "Unsupported test ABI $abi." }
    }
    # One APK for all three processes. Reinstalling between phases risks
    # losing the database if the device runs out of space.
    & flutter build apk --debug --no-pub --target integration_test/offline_device.dart "--target-platform=$platform" `
        "--dart-define=DEVICE_TEST_RUN=$stamp" `
        "--dart-define=DEVICE_TEST_EMAIL=$testEmail" `
        "--dart-define=DEVICE_TEST_PASSWORD=$testPassword" `
        "--dart-define=HEDRION_API_URL=$ApiUrl" `
        "--dart-define=DEVICE_TEST_EXPECT_CONFLICT=$($WithConflict.IsPresent.ToString().ToLowerInvariant())"
    if ($LASTEXITCODE -ne 0) { throw 'Test APK build failed.' }
    & $Adb -s $DeviceId install -t -r build/app/outputs/flutter-apk/app-debug.apk
    if ($LASTEXITCODE -ne 0) { throw 'Test APK install failed. Check free space on the selected test emulator.' }
    Invoke-Phase 'prepare'
    # Check the same ID against the host API, independent of the device store.
    $loginBody = @{ email=$testEmail; password=$testPassword } | ConvertTo-Json
    $session = Invoke-RestMethod -Method Post -Uri "$HostApiUrl/api/v1/auth/login" -ContentType 'application/json' -Body $loginBody
    $headers = @{ Authorization="Bearer $($session.token)" }
    $library = Invoke-RestMethod -Uri "$HostApiUrl/api/v1/assets" -Headers $headers
    if ($library.assets.Count -ne 1) { throw 'Expected the isolated test account to own one model.' }
    $asset = $library.assets[0]
    $testAssetId = $asset.id
    $networkDisabled = $true
    & $Adb -s $DeviceId shell cmd connectivity airplane-mode enable
    & $Adb -s $DeviceId shell svc wifi disable
    & $Adb -s $DeviceId shell svc data disable
    Invoke-Phase 'offline'
    if ($WithConflict) {
        # A second authenticated client edits the same record while Android is offline.
        $patch = @{ title='Izmena sa drugog klijenta'; baseRevision=$asset.revision } | ConvertTo-Json
        Invoke-RestMethod -Method Patch -Uri "$HostApiUrl/api/v1/assets/$($asset.id)" -Headers $headers -ContentType 'application/json' -Body $patch | Out-Null
        Write-Output 'Concurrent edit recorded; Android must roll back the losing edit and show a persistent rejection.'
    }
    & $Adb -s $DeviceId shell cmd connectivity airplane-mode disable
    & $Adb -s $DeviceId shell svc wifi enable
    & $Adb -s $DeviceId shell svc data enable
    $networkDisabled = $false
    Invoke-Phase 'sync'
} finally {
    if ($networkDisabled) {
        & $Adb -s $DeviceId shell cmd connectivity airplane-mode disable
        & $Adb -s $DeviceId shell svc wifi enable
        & $Adb -s $DeviceId shell svc data enable
    }
    Pop-Location
}

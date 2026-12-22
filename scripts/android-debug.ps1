# Build outside the synced Drive folder. Use a fresh directory for each build.
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot -Parent
$stage = Join-Path $env:TEMP ("aquario-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path "$stage/scripts" -Force | Out-Null
Write-Host "Build: $stage"
foreach ($item in "package.json","package-lock.json","capacitor.config.json","scripts/mobile.mjs","scripts/native.js","js","css","icons","android") {
    Copy-Item (Join-Path $root $item) (Join-Path $stage $item) -Recurse -Exclude build,.gradle,local.properties,*.keystore,*.jks
}
Push-Location $stage
try {
    if (!$env:ANDROID_HOME) { $env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk" }
    npm.cmd ci --no-audit --no-fund
    if ($LASTEXITCODE) { throw "npm ci failed" }
    npm.cmd run android:sync
    if ($LASTEXITCODE) { throw "Capacitor sync failed" }
    Set-Location android
    .\gradlew.bat assembleDebug
    if ($LASTEXITCODE) { throw "Gradle build failed" }
    $meta = Get-Content app/build/outputs/apk/debug/output-metadata.json -Raw | ConvertFrom-Json
    $version = $meta.elements[0].versionName
    if (!$version) { throw "Missing versionName" }
    $folder = Join-Path $root "versões do APK"
    [IO.Directory]::CreateDirectory($folder) | Out-Null
    $target = Join-Path $folder "$version - Controle de Aquario.apk"
    [IO.File]::Copy((Join-Path $PWD "app/build/outputs/apk/debug/app-debug.apk"), $target, $false)
    Write-Host $target
} finally {
    Pop-Location
}

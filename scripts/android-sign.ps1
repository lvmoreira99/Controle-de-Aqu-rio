param(
    [Parameter(Mandatory)] [string]$Bundle,
    [Parameter(Mandatory)] [string]$Bundletool,
    [switch]$CreateKey
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$bin = Join-Path $env:JAVA_HOME 'bin'
$folder = Join-Path $root 'Play Store'
$key = Join-Path $folder 'pettricor-upload.keystore'
$secrets = Join-Path $env:USERPROFILE '.android/pettricor'
$secret = Join-Path $secrets 'controleaquario.xml'
[IO.Directory]::CreateDirectory($folder) | Out-Null
function Test-AndroidBundle($file) {
    & "$bin/java.exe" -jar $Bundletool validate "--bundle=$file" | Out-Null
    if ($LASTEXITCODE) { throw 'Invalid Android bundle' }
}
Test-AndroidBundle $Bundle
$xml = & "$bin/java.exe" -jar $Bundletool dump manifest "--bundle=$Bundle"
if ($LASTEXITCODE) { throw 'Manifest unavailable' }
$manifest = ([xml]($xml -join "`n")).manifest
if ($manifest.package -ne 'br.com.pettricor.controleaquario' -or $manifest.application.debuggable -eq 'true') { throw 'Wrong package or debug enabled' }
$version = $manifest.versionName
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Invalid version' }
$target = Join-Path $folder "$version - Controle de Aquario.aab"
if (Test-Path $target) { throw 'Bundle already exists' }
try {
    if ($CreateKey) {
        if ((Test-Path $key) -or (Test-Path $secret)) { throw 'Existing upload key or password' }
        [IO.Directory]::CreateDirectory($secrets) | Out-Null
        $bytes = New-Object byte[] 32
        [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
        $env:PETTRICOR_UPLOAD_PASSWORD = [Convert]::ToBase64String($bytes)
        ConvertTo-SecureString $env:PETTRICOR_UPLOAD_PASSWORD -AsPlainText -Force | Export-Clixml -Path $secret -NoClobber
        & "$bin/keytool.exe" -genkeypair -keystore $key -storetype PKCS12 -alias upload -storepass:env PETTRICOR_UPLOAD_PASSWORD -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=Pettricor, C=BR'
        if ($LASTEXITCODE) { throw 'Key creation failed' }
    }
    $env:PETTRICOR_UPLOAD_PASSWORD = [Net.NetworkCredential]::new('', (Import-Clixml $secret)).Password
    & "$bin/jarsigner.exe" -keystore $key -storepass:env PETTRICOR_UPLOAD_PASSWORD -signedjar $target $Bundle upload
    if ($LASTEXITCODE) { throw 'Signing failed' }
    & "$bin/jarsigner.exe" -verify -keystore $key -storepass:env PETTRICOR_UPLOAD_PASSWORD $target upload
    if ($LASTEXITCODE) { throw 'Verification failed' }
    Test-AndroidBundle $target
    Get-Item $target | Select-Object Name,Length
} finally {
    Remove-Item Env:PETTRICOR_UPLOAD_PASSWORD -ErrorAction SilentlyContinue
}


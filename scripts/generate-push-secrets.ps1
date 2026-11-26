param(
  [Parameter(Mandatory = $true)]
  [ValidatePattern('^(mailto:.+|https://.+)$')]
  [string]$VapidSubject
)

$ErrorActionPreference = "Stop"
$outputPath = Join-Path $env:USERPROFILE "controle-de-aquario-push-secrets.json"

if (Test-Path -LiteralPath $outputPath) {
  throw "The output file already exists. Move it securely before generating another key pair."
}

function ConvertTo-Base64Url([byte[]]$bytes) {
  return [Convert]::ToBase64String($bytes).TrimEnd("=").Replace("+", "-").Replace("/", "_")
}

$ecdsa = [System.Security.Cryptography.ECDsa]::Create(
  [System.Security.Cryptography.ECCurve]::NamedCurves.nistP256
)
try {
  $parameters = $ecdsa.ExportParameters($true)
} finally {
  $ecdsa.Dispose()
}

$publicKeyBytes = New-Object byte[] 65
$publicKeyBytes[0] = 4
[Array]::Copy($parameters.Q.X, 0, $publicKeyBytes, 1, 32)
[Array]::Copy($parameters.Q.Y, 0, $publicKeyBytes, 33, 32)

$webhookBytes = New-Object byte[] 32
$random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
try {
  $random.GetBytes($webhookBytes)
} finally {
  $random.Dispose()
}

$secrets = [ordered]@{
  VAPID_PUBLIC_KEY  = ConvertTo-Base64Url $publicKeyBytes
  VAPID_PRIVATE_KEY = ConvertTo-Base64Url $parameters.D
  VAPID_SUBJECT     = $VapidSubject
  PUSH_WEBHOOK_SECRET = ConvertTo-Base64Url $webhookBytes
}

$secrets | ConvertTo-Json | Set-Content -LiteralPath $outputPath -Encoding UTF8
Write-Output "Push secrets generated at $outputPath"
Write-Output "Keep this file private. Enter the values in Supabase secrets and Vault, then securely delete the file."

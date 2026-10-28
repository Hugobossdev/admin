param(
  [string]$ApiBaseUrl = '',
  [switch]$Build
)
$ErrorActionPreference = 'Stop'
$adminRoot = Split-Path $PSScriptRoot -Parent
$envFile = Join-Path $adminRoot '.env'
if (-not (Test-Path -LiteralPath $envFile)) {
  throw 'Copier .env.example vers .env et renseigner API_BASE_URL.'
}
$configuredUrl = $ApiBaseUrl
if (-not $configuredUrl) {
  foreach ($line in Get-Content -LiteralPath $envFile) {
    if ($line -match '^\s*API_BASE_URL\s*=(.*)$') {
      $configuredUrl = $Matches[1].Trim().Trim('"').Trim("'")
    }
  }
}
$parsedUrl = $null
if (-not [uri]::TryCreate($configuredUrl, [UriKind]::Absolute, [ref]$parsedUrl) -or
    $parsedUrl.Scheme -notin @('http', 'https') -or $parsedUrl.UserInfo -or
    $parsedUrl.Query -or $parsedUrl.Fragment -or $parsedUrl.AbsolutePath.TrimEnd('/') -ne '/api/v1') {
  throw 'API_BASE_URL doit être une URL HTTP(S) absolue se terminant par /api/v1.'
}
if ($parsedUrl.Scheme -ne 'https' -and $parsedUrl.Host -notin @('localhost', '127.0.0.1')) {
  throw 'HTTPS est requis pour une API distante.'
}
Push-Location $adminRoot
try {
  $defines = @("--dart-define-from-file=$envFile")
  if ($ApiBaseUrl) { $defines += "--dart-define=API_BASE_URL=$ApiBaseUrl" }
  if ($Build) { flutter build web --no-wasm-dry-run @defines }
  else { flutter run -d chrome --web-port=3001 @defines }
  if ($LASTEXITCODE -ne 0) { throw 'La commande Flutter a échoué.' }
} finally { Pop-Location }

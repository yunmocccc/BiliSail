param(
  [switch]$SkipPub,
  [switch]$EnforceLockfile,
  [ValidateSet('All', 'Lint', 'RootTests', 'PackageTests')]
  [string]$Stage = 'All',
  [ValidateRange(1, 64)]
  [int]$TotalShards = 1,
  [ValidateRange(0, 63)]
  [int]$ShardIndex = 0,
  [switch]$SkipMuxTests
)
$ErrorActionPreference = 'Stop'
$repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$flutterRevision = (Get-Content -LiteralPath (Join-Path $repoRoot '.flutter-version') -Raw).Trim()
if ($ShardIndex -ge $TotalShards) { throw 'ShardIndex must be less than TotalShards.' }
if (($TotalShards -ne 1 -or $ShardIndex -ne 0) -and $Stage -ne 'RootTests') {
  throw 'Test shards are only supported by the RootTests stage.'
}
if ($SkipMuxTests -and $Stage -ne 'PackageTests') {
  throw 'SkipMuxTests is only supported by the PackageTests stage with a separate native mux job.'
}
$runLint = $Stage -in @('All', 'Lint')
$runRootTests = $Stage -in @('All', 'RootTests')
$runPackageTests = $Stage -in @('All', 'PackageTests')
$packages = @('bili_api', 'bili_player', 'bili_danmaku', 'bili_mux')
$testPackages = @($packages | Where-Object { !$SkipMuxTests -or $_ -ne 'bili_mux' })

function Invoke-Check([string]$Executable, [string[]]$Parameters) {
  & $Executable @Parameters
  if ($LASTEXITCODE -ne 0) {
    throw "$Executable $($Parameters -join ' ') failed: $LASTEXITCODE"
  }
}

function Invoke-PubCheck([string]$Executable, [string[]]$Parameters) {
  $checkCanonical = $runLint -and $EnforceLockfile
  if ($checkCanonical) {
    $lockHash = (Get-FileHash -LiteralPath 'pubspec.lock' -Algorithm SHA256).Hash
  }
  Invoke-Check $Executable $Parameters
  if ($checkCanonical) {
    # Flutter builds rerun ordinary Pub to regenerate plugin registrants.
    # Strict resolution alone accepts noncanonical YAML without rewriting it.
    Invoke-Check $Executable @('pub', 'get')
    if ((Get-FileHash -LiteralPath 'pubspec.lock' -Algorithm SHA256).Hash -ne $lockHash) {
      throw "pub get changed pubspec.lock. Regenerate it with Flutter $flutterRevision and commit the generated lockfile."
    }
  }
}

Push-Location $repoRoot
try {
  if ($runLint) {
    & (Join-Path $PSScriptRoot 'test-pub-lockfile.ps1')
    & (Join-Path $PSScriptRoot 'test-ios-package-validation.ps1')
    Invoke-Check python @((Join-Path $PSScriptRoot 'check-ipad-port.py'))
    Invoke-Check python @('-m', 'unittest', 'discover', '-s', 'tool', '-p', 'test_sqlite_assets.py')
  }
  # A cold Windows SDK can emit pub bootstrap output before the machine JSON.
  Invoke-Check flutter @('--version')
  $sdk = (& flutter --version --machine | ConvertFrom-Json)
  if ($sdk.channel -cne 'main' -or $sdk.frameworkRevision -cne $flutterRevision) {
    throw "This checkout requires Flutter main at $flutterRevision. Found $($sdk.channel) at $($sdk.frameworkRevision)."
  }
  $pubArgs = @('pub', 'get')
  if ($EnforceLockfile) { $pubArgs += '--enforce-lockfile' }
  if (!$SkipPub) {
    if ($runLint -or $runRootTests) { Invoke-PubCheck flutter $pubArgs }
    # Root analysis scans every package, including its tests and dev dependencies.
    $pubPackages = if ($runLint) { $packages } elseif ($runPackageTests) { $testPackages } else { @() }
    foreach ($package in $pubPackages) {
      Push-Location (Join-Path $repoRoot "packages/$package")
      try {
        $runner = if ($package -eq 'bili_api') { 'dart' } else { 'flutter' }
        Invoke-PubCheck $runner $pubArgs
      } finally { Pop-Location }
    }
  }
  if ($runLint) {
    # Native-source checks resolve the locked package through package_config.
    # A cold CI checkout must finish Pub before loading these test modules.
    Invoke-Check python @('-m', 'unittest', 'discover', '-s', 'tool', '-p', 'test_ios_sideload.py')
    Invoke-Check dart @('format', '--output=none', '--set-exit-if-changed', 'lib', 'test', 'third_party/smooth_scroll_multiplatform/lib', 'third_party/flutter_markdown_plus/lib')
    foreach ($package in $packages) {
      Push-Location (Join-Path $repoRoot "packages/$package")
      try {
        Invoke-Check dart @('format', '--output=none', '--set-exit-if-changed', 'lib', 'test')
      } finally { Pop-Location }
    }
    Invoke-Check flutter @('analyze', '--no-pub')
  }
  if ($runRootTests) {
    Invoke-Check python @((Join-Path $PSScriptRoot 'prepare-sqlite-assets.py'))
    $testArgs = @('test', '--no-pub')
    if ($TotalShards -gt 1) {
      $testArgs += @('--total-shards', "$TotalShards", '--shard-index', "$ShardIndex")
    }
    Invoke-Check flutter $testArgs
  }
  if ($runPackageTests) {
    foreach ($package in $testPackages) {
      Push-Location (Join-Path $repoRoot "packages/$package")
      try {
        $runner = if ($package -eq 'bili_api') { 'dart' } else { 'flutter' }
        $testArgs = @('test')
        if ($runner -eq 'flutter') { $testArgs += '--no-pub' }
        Invoke-Check $runner $testArgs
      } finally { Pop-Location }
    }
  }
} finally { Pop-Location }

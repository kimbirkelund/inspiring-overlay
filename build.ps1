#!/usr/bin/env pwsh
<#
.SYNOPSIS
  Build / test / lint / release entry point for inspiring-overlay.

.DESCRIPTION
  The three test tiers (see docs/testing.md) are selected with -Kinds:
    Unit         fast, isolated logic tests (cargo test, then vitest)
    Integration  adapters against the real desktop session (cargo test -- --ignored)
    Acceptance   cucumber-js driving the built app as a black box
  Narrow a tier with -UnitFilter / -IntegrationFilter (test filter names) and
  -AcceptancePaths (feature files or directories passed to cucumber-js). Each, when
  given, replaces that tier's default suites or feature paths.
  Operator runs the attended @operator scenarios (cucumber-js -p operator); it
  prompts a human at the terminal, so it is never part of All.
  Acceptance and Operator refuse to run while inspiring-overlay is running. On macOS,
  Acceptance is skipped when a permission it needs is missing.

  -UnitFilter narrows both unit runners to tests whose name matches any of the given
  values; a filter that matches no test in either runner fails. So does an
  -IntegrationFilter that matches no integration test.

  -Scope narrows the unit tier and lint by whether the result depends on the OS:
    Portable     everything but the app crate's tests and clippy; needs no Tauri
                 system libraries
    Platform     only the app crate's tests, or only clippy
    All          both (default)

  Install (-DoInstall) installs the npm dependencies and shows the Rust toolchain.
  Build (-DoBuild) builds the frontend, the app and, on macOS, the acceptance tier's
  native tools (into build/tools/); so does testing the Acceptance or Operator kind.
  -Configuration release builds through the Tauri CLI; only that build is stamped
  with -Version. On macOS, both sign the app with the keychain identity named by the
  environment variable INSPIRING_OVERLAY_SIGN_IDENTITY, if it is set.
  Run (-DoRun) builds (unless -SkipBuild) and starts the app with -RunArgs.
  Package (-DoPackage) writes a zip and its .sha256 to dist/: a universal .app on
  macOS, the .exe on Windows. The Release workflow attaches everything in dist/ to
  the GitHub Release.

  Lint (-DoLint) covers code and docs:
    Docs       prettier (markdown, JSON, YAML incl. .github workflows, JS harness)
    Rust       cargo fmt, cargo clippy
    TypeScript tsc (type check only)
    PowerShell PSScriptAnalyzer
    Workflows  actionlint (check-only; skipped if not installed)
  Add -Fix to auto-format in place instead of only checking; clippy, tsc and
  actionlint only run when checking.

  Release orchestration drives the GitHub workflows via gh and watches them (plus
  the runs they trigger) to completion. Both preflight that the working tree is
  clean and the current branch is in sync with its upstream:
    -DoPrepareRelease   dispatches prepare-rc.yml on main (add -Major to bump the
                        major version instead of the minor).
    -DoFinalizeRelease  finds the single outstanding rc/* branch (fails unless
                        exactly one) and dispatches tag-rc.yml on it.

.EXAMPLE
  ./build.ps1 -DoInstall
  ./build.ps1 -DoBuild
  ./build.ps1 -DoTest -Kinds Unit
  ./build.ps1 -DoTest -Kinds Acceptance -AcceptancePaths docs/features/<name>/acceptance/<name>.feature
  ./build.ps1 -DoTest -Kinds Operator      # attended scenarios; needs a human at the terminal
  ./build.ps1 -DoLint            # check only (fails on violations)
  ./build.ps1 -DoLint -Fix       # auto-format in place
  ./build.ps1 -DoLint -Scope Platform      # clippy only
  ./build.ps1 -DoPackage -Version 1.2.3
  ./build.ps1 -DoPrepareRelease            # cut a release candidate (minor bump)
  ./build.ps1 -DoPrepareRelease -Major     # cut a release candidate (major bump)
  ./build.ps1 -DoFinalizeRelease           # finalize the outstanding rc/* branch
#>
[CmdletBinding(DefaultParameterSetName = 'None')]
param(
  [Parameter(ParameterSetName = 'Install')]
  [switch]$DoInstall,

  [Parameter(ParameterSetName = 'Build')]
  [switch]$DoBuild,

  [Parameter(ParameterSetName = 'Test')]
  [switch]$DoTest,

  [Parameter(ParameterSetName = 'Lint')]
  [switch]$DoLint,

  [Parameter(ParameterSetName = 'Package')]
  [switch]$DoPackage,

  [Parameter(ParameterSetName = 'Run')]
  [switch]$DoRun,

  [Parameter(ParameterSetName = 'PrepareRelease')]
  [switch]$DoPrepareRelease,

  [Parameter(ParameterSetName = 'FinalizeRelease')]
  [switch]$DoFinalizeRelease,

  [Parameter(ParameterSetName = 'Lint')]
  [switch]$Fix,

  [Parameter(ParameterSetName = 'Test')]
  [Parameter(ParameterSetName = 'Lint')]
  [ValidateSet('All', 'Portable', 'Platform')]
  [string]$Scope = 'All',

  [Parameter(ParameterSetName = 'PrepareRelease')]
  [switch]$Major,

  [Parameter(ParameterSetName = 'Run')]
  [string[]]$RunArgs = @(),

  [Parameter(ParameterSetName = 'Test')]
  [ValidateSet('All', 'Unit', 'Integration', 'Acceptance', 'Operator')]
  [string[]]$Kinds = @('All'),

  [Parameter(ParameterSetName = 'Test')]
  [string[]]$UnitFilter = @(),

  [Parameter(ParameterSetName = 'Test')]
  [string[]]$IntegrationFilter = @(),

  [Parameter(ParameterSetName = 'Test')]
  [string[]]$AcceptancePaths = @(),

  [Parameter(ParameterSetName = 'Build')]
  [Parameter(ParameterSetName = 'Test')]
  [Parameter(ParameterSetName = 'Run')]
  [ValidateSet('debug', 'release')]
  [string]$Configuration = 'debug',

  [Parameter(ParameterSetName = 'Build')]
  [Parameter(ParameterSetName = 'Package')]
  [string]$Version,

  [Parameter(ParameterSetName = 'Test')]
  [Parameter(ParameterSetName = 'Run')]
  [switch]$SkipBuild,

  [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$PSScriptAnalyzerVersion = '1.25.0'

function Write-Step($msg) { if (-not $Quiet) { Write-Host "==> $msg" -ForegroundColor Cyan } }
function Write-Skip($msg) { Write-Host "--- skipped: $msg" -ForegroundColor Yellow }
function Invoke-Checked($file, [string[]]$argv)
{
  & $file @argv
  if ($LASTEXITCODE -ne 0) { throw "$file $($argv -join ' ') exited $LASTEXITCODE" }
}

# Comma-separated values arrive as one string through `pwsh -File`, so split them.
function Split-List([string[]]$values)
{
  @($values | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

# Invoke-ScriptAnalyzer in-process intermittently throws a rule-level NRE and then leaves
# pwsh hanging on leaked runspace-pool threads, so run it in a child and retry crashes and
# hangs until an overall deadline. The child publishes its result via an atomic rename; the
# parent takes it as soon as it appears and kills the child, since the child may never exit.
function Invoke-ScriptAnalyzerIsolated([string[]]$Paths, [string]$Settings)
{
  if (-not $Paths) { return @() }
  $timeoutSec = 120
  $childScript = @'
$ErrorActionPreference = 'Stop'
$result = $env:BUILD_SA_RESULT
Import-Module PSScriptAnalyzer -RequiredVersion $env:BUILD_SA_VERSION -ErrorAction SilentlyContinue -ErrorVariable importError
if (-not (Get-Module PSScriptAnalyzer))
{
  $installed = (Get-Module -ListAvailable PSScriptAnalyzer).Version -join ', '
  Set-Content -LiteralPath "$result.tmp" -Value "installed: $(if ($installed) { $installed } else { 'none' }); $($importError[0].Exception.Message)" -Encoding utf8
  Move-Item -LiteralPath "$result.tmp" -Destination "$result.fatal"
  [Environment]::Exit(0)
}
try
{
  $paths = @($env:BUILD_SA_PATHS | ConvertFrom-Json)
  # The first analysis in a fresh process hits a startup race (NRE in UseCorrectCasing) ~1 in 5;
  # a throwaway pass absorbs it so the real one almost never sees it.
  try { $null = Invoke-ScriptAnalyzer -Path $paths[0] -Settings $env:BUILD_SA_SETTINGS -ErrorAction Stop }
  catch { }
  $findings = @($paths | ForEach-Object { Invoke-ScriptAnalyzer -Path $_ -Settings $env:BUILD_SA_SETTINGS -ErrorAction Stop } |
    Select-Object RuleName, @{ N = 'Severity'; E = { [string]$_.Severity } }, ScriptPath, Line, Message)
  $json = if ($findings.Count -eq 0) { '[]' } else { ConvertTo-Json -InputObject $findings -Depth 4 -AsArray }
  Set-Content -LiteralPath "$result.tmp" -Value $json -Encoding utf8
  Move-Item -LiteralPath "$result.tmp" -Destination "$result.ok"
}
catch
{
  Set-Content -LiteralPath "$result.tmp" -Value ($_ | Out-String) -Encoding utf8
  Move-Item -LiteralPath "$result.tmp" -Destination "$result.err"
}
[Environment]::Exit(0)
'@
  $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childScript))
  $deadline = [DateTime]::UtcNow.AddSeconds($timeoutSec)
  $lastError = ''
  for ($attempt = 1; ; $attempt++)
  {
    $base = (New-TemporaryFile).FullName
    $errFile = "$base.stderr"
    $env:BUILD_SA_PATHS = ConvertTo-Json -InputObject @($Paths) -Compress
    $env:BUILD_SA_SETTINGS = $Settings
    $env:BUILD_SA_VERSION = $PSScriptAnalyzerVersion
    $env:BUILD_SA_RESULT = $base
    $proc = $null
    try
    {
      $proc = Start-Process ([Environment]::ProcessPath) -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded) `
        -RedirectStandardOutput "$base.stdout" -RedirectStandardError $errFile -PassThru -NoNewWindow
      while (-not (Test-Path -LiteralPath "$base.ok") -and -not (Test-Path -LiteralPath "$base.err") -and
        -not (Test-Path -LiteralPath "$base.fatal") -and
        -not $proc.HasExited -and [DateTime]::UtcNow -lt $deadline)
      {
        Start-Sleep -Milliseconds 100
      }
      if (Test-Path -LiteralPath "$base.ok")
      {
        $json = Get-Content -Raw -LiteralPath "$base.ok"
        return @(ConvertFrom-Json -InputObject $json)
      }
      if (Test-Path -LiteralPath "$base.fatal")
      {
        $detail = (Get-Content -Raw -LiteralPath "$base.fatal").Trim()
        throw ("PSScriptAnalyzer $PSScriptAnalyzerVersion could not be loaded ($detail). The isolation/warm-up/retry " +
          'workaround in Invoke-ScriptAnalyzerIsolated targets the first-call NRE in UseCorrectCasing in that exact version; ' +
          'check whether upstream fixed it before bumping $PSScriptAnalyzerVersion, and drop the workaround if so. ' +
          "To install the pinned version: Install-Module PSScriptAnalyzer -RequiredVersion $PSScriptAnalyzerVersion -Scope CurrentUser")
      }
      $stderr = if (Test-Path -LiteralPath $errFile) { Get-Content -Raw -LiteralPath $errFile } else { '' }
      if (Test-Path -LiteralPath "$base.err") { $lastError = Get-Content -Raw -LiteralPath "$base.err" }
      elseif ($proc.HasExited) { $lastError = "exit code $($proc.ExitCode): $stderr" }
      else { $lastError = "no result before the ${timeoutSec}s deadline: $stderr" }
    }
    finally
    {
      if ($proc -and -not $proc.HasExited) { $proc.Kill($true) }
      Remove-Item "$base*" -ErrorAction SilentlyContinue
      Remove-Item Env:BUILD_SA_PATHS, Env:BUILD_SA_SETTINGS, Env:BUILD_SA_RESULT, Env:BUILD_SA_VERSION -ErrorAction SilentlyContinue
    }
    if ([DateTime]::UtcNow -ge $deadline) { break }
    $remaining = [int]($deadline - [DateTime]::UtcNow).TotalSeconds
    Write-Host "--- retry: PSScriptAnalyzer attempt $attempt failed, ${remaining}s left ($lastError)" -ForegroundColor Yellow
  }
  throw "PSScriptAnalyzer failed for ${timeoutSec}s: $lastError"
}

function Install-NodeModule
{
  if (-not (Test-Path 'node_modules')) { Invoke-Checked 'npm' @('install') }
}

# The app crate embeds build/web at compile time, so cargo cannot compile it without the folder.
function Initialize-WebOutputFolder
{
  New-Item -ItemType Directory -Force -Path (Join-Path $PSScriptRoot 'build/web') | Out-Null
}

function Get-TargetFolder
{
  if ($env:CARGO_TARGET_DIR) { $env:CARGO_TARGET_DIR } else { Join-Path $PSScriptRoot 'target' }
}

function Build-AcceptanceTool
{
  if (-not $IsMacOS) { return }
  $folder = Join-Path $PSScriptRoot 'build/tools'
  New-Item -ItemType Directory -Force -Path $folder | Out-Null
  foreach ($source in Get-ChildItem -Path (Join-Path $PSScriptRoot 'acceptance/tools/macos') -Filter *.swift -File)
  {
    $tool = Join-Path $folder $source.BaseName
    if ((Test-Path -LiteralPath $tool) -and (Get-Item -LiteralPath $tool).LastWriteTimeUtc -ge $source.LastWriteTimeUtc) { continue }
    Write-Step "swiftc $($source.Name)"
    Invoke-Checked 'swiftc' @('-O', '-o', $tool, $source.FullName)
  }
}

function Get-AppBinary
{
  $name = if ($IsWindows) { 'inspiring-overlay.exe' } else { 'inspiring-overlay' }
  Join-Path (Get-TargetFolder) "$Configuration/$name"
}

# cargo signs ad hoc, which gives every build a new identity to the macOS privacy settings.
function Add-AppSignature
{
  if (-not $IsMacOS -or -not $env:INSPIRING_OVERLAY_SIGN_IDENTITY) { return }
  Write-Step "codesign as $env:INSPIRING_OVERLAY_SIGN_IDENTITY"
  $identifier = (Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'src-tauri/tauri.conf.json') | ConvertFrom-Json).identifier
  Invoke-Checked 'codesign' @('--force', '--sign', $env:INSPIRING_OVERLAY_SIGN_IDENTITY, '--identifier', $identifier, (Get-AppBinary))
}

function Confirm-NoRunningApp
{
  $running = @(Get-Process -Name 'inspiring-overlay' -ErrorAction SilentlyContinue)
  if ($running) { throw "inspiring-overlay is running (process $($running.Id -join ', ')). Quit it and rerun: only one instance can run at a time." }
}

# Says what the user has to grant before the acceptance tier can run, or nothing when it can.
function Get-MissingGrant
{
  if (-not $IsMacOS) { return }
  $missing = & node 'acceptance/lib/preflight.mjs'
  if ($LASTEXITCODE -ne 0) { throw "The acceptance preflight exited $LASTEXITCODE" }
  $missing
}

function Invoke-TauriBuild([string[]]$argv, [string]$AppVersion)
{
  $configFile = $null
  try
  {
    if ($AppVersion)
    {
      $configFile = Join-Path ([System.IO.Path]::GetTempPath()) "tauri-version-$PID.json"
      Set-Content -LiteralPath $configFile -Value (ConvertTo-Json -InputObject @{ version = $AppVersion })
      $argv += @('--config', $configFile)
    }
    Invoke-Checked 'npx' (@('--no-install', 'tauri', 'build') + $argv)
  }
  finally
  {
    if ($configFile) { Remove-Item -LiteralPath $configFile -ErrorAction SilentlyContinue }
  }
}

function Get-CargoTestCount($output)
{
  $count = 0
  foreach ($match in ($output | Select-String -Pattern '^test result: \w+\. (\d+) passed; (\d+) failed'))
  {
    $count += [int]$match.Matches[0].Groups[1].Value + [int]$match.Matches[0].Groups[2].Value
  }
  $count
}

# Runs cargo test, then vitest. A filtered run must execute at least one test across the two.
function Invoke-UnitTest([string[]]$filters, [string]$TestScope)
{
  Install-NodeModule
  Initialize-WebOutputFolder
  $cargoArgs = @('test') + $(switch ($TestScope)
    {
      'Portable' { '--workspace', '--exclude', 'inspiring-overlay' }
      'Platform' { '--package', 'inspiring-overlay' }
      default { , '--workspace' }
    })
  if ($filters) { $cargoArgs += @('--') + $filters }
  & cargo @cargoArgs | Tee-Object -Variable cargoOutput | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "cargo $($cargoArgs -join ' ') exited $LASTEXITCODE" }

  if ($TestScope -eq 'Platform')
  {
    if ($filters -and (Get-CargoTestCount $cargoOutput) -eq 0) { throw "No unit test matches: $($filters -join ', ')" }
    return
  }

  # node directly: the .cmd shim npx uses on Windows would interpret the | in the pattern.
  $vitestArgs = @('node_modules/vitest/vitest.mjs', 'run')
  if (-not $filters)
  {
    Invoke-Checked 'node' $vitestArgs
    return
  }

  $report = Join-Path ([System.IO.Path]::GetTempPath()) "vitest-$PID.json"
  $pattern = ($filters | ForEach-Object { [regex]::Escape($_) }) -join '|'
  try
  {
    Invoke-Checked 'node' ($vitestArgs + @('-t', $pattern, '--reporter=default', '--reporter=json', "--outputFile.json=$report"))
    $vitest = Get-Content -Raw -LiteralPath $report | ConvertFrom-Json
  }
  finally { Remove-Item -LiteralPath $report -ErrorAction SilentlyContinue }

  $count = $vitest.numPassedTests + $vitest.numFailedTests + (Get-CargoTestCount $cargoOutput)
  if ($count -eq 0) { throw "No unit test matches: $($filters -join ', ')" }
}

# Runs one test at a time: they share the desktop.
function Invoke-IntegrationTest([string[]]$filters)
{
  Initialize-WebOutputFolder
  $cargoArgs = @('test', '--workspace', '--', '--ignored', '--test-threads=1') + $filters
  & cargo @cargoArgs | Tee-Object -Variable cargoOutput | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "cargo $($cargoArgs -join ' ') exited $LASTEXITCODE" }
  if ((Get-CargoTestCount $cargoOutput) -eq 0) { throw "No integration test matches: $($filters -join ', ')" }
}

# --- release orchestration helpers (-DoPrepareRelease / -DoFinalizeRelease) ---

function Confirm-GhReady
{
  if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw 'GitHub CLI (gh) not found on PATH.' }
  gh auth status *> $null
  if ($LASTEXITCODE -ne 0) { throw 'gh is not authenticated - run: gh auth login' }
}

# Release operations dispatch against main; refuse to run from any other branch so
# it's obvious what state is being released.
function Confirm-OnMain
{
  $branch = git rev-parse --abbrev-ref HEAD
  if ($LASTEXITCODE -ne 0) { throw 'git rev-parse failed (not a git repository?)' }
  if ($branch -ne 'main') { throw "Release operations must run from 'main' (currently on '$branch')." }
}

# Guard against operating on a dirty or out-of-sync tree, so a dispatched release
# never silently omits (or is surprised by) local/remote changes.
function Confirm-CleanAndSynced
{
  $status = git status --porcelain
  if ($LASTEXITCODE -ne 0) { throw 'git status failed (not a git repository?)' }
  if ($status) { throw "Working tree is not clean; commit or stash first:`n$status" }

  Write-Step 'Fetching origin'
  Invoke-Checked 'git' @('fetch', '--quiet', 'origin')

  $upstream = git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>$null
  if ($LASTEXITCODE -ne 0 -or -not $upstream) { throw 'Current branch has no upstream; push and track it first.' }
  $counts = (git rev-list --left-right --count '@{u}...HEAD').Trim() -split '\s+'
  $behind = [int]$counts[0]
  $ahead = [int]$counts[1]
  if ($behind -ne 0) { throw "Current branch is behind $upstream by $behind commit(s); pull first." }
  if ($ahead -ne 0) { throw "Current branch is ahead of $upstream by $ahead commit(s); push first." }
}

# Snapshot the ids of recent runs, so a dispatch's run (and the runs it triggers) can
# be identified as ids not present before it - avoids any wall-clock/timezone math.
function Get-RunIdSet
{
  $set = @{}
  gh run list --limit 100 --json databaseId --jq '.[].databaseId' |
    ForEach-Object { $set[[string]$_] = $true }
  return $set
}

# Watch a run to completion, then fail only on a genuine failure conclusion. Runs that
# conclude 'skipped' or 'neutral' (e.g. path-filtered or non-applicable triggered
# workflows like Auto-approve Renovate) are not failures. --exit-status can't be used:
# it treats skipped/neutral as failures too.
function Confirm-RunSucceeded([string]$id, [string]$name)
{
  gh run watch $id
  $conclusion = gh run view $id --json conclusion --jq '.conclusion'
  if ($conclusion -in @('failure', 'timed_out', 'startup_failure', 'cancelled', 'action_required'))
  {
    throw "Run $id ($name) concluded '$conclusion'."
  }
}

# Find and watch the run a dispatch created (a run id on $ref not in $baseline).
function Wait-DispatchedRun([string]$workflow, [string]$ref, [hashtable]$baseline)
{
  $id = $null
  for ($i = 0; $i -lt 30 -and -not $id; $i++)
  {
    Start-Sleep 2
    $ids = gh run list --workflow $workflow --branch $ref --limit 10 --json databaseId --jq '.[].databaseId'
    $id = $ids | Where-Object { -not $baseline.ContainsKey([string]$_) } | Select-Object -First 1
  }
  if (-not $id) { throw "Timed out finding the dispatched $workflow run." }
  Write-Step "Watching $workflow run $id"
  Confirm-RunSucceeded -id $id -name $workflow
}

# Watch every run not in $baseline (release.yml on the tag/branch push, PR CI, etc.)
# until they settle - three consecutive polls with no active run - so late-appearing
# triggered runs are still caught.
function Wait-TriggeredRun([hashtable]$baseline)
{
  $idle = 0
  for ($pass = 0; $pass -lt 240; $pass++)
  {
    $runs = gh run list --limit 50 --json 'databaseId,workflowName,status' | ConvertFrom-Json
    $active = @($runs |
        Where-Object { -not $baseline.ContainsKey([string]$_.databaseId) } |
        Where-Object { $_.status -in @('queued', 'in_progress', 'requested', 'waiting', 'pending') })
    if ($active.Count -gt 0)
    {
      $idle = 0
      foreach ($r in $active)
      {
        Write-Step "Watching triggered run: $($r.workflowName) [$($r.databaseId)]"
        Confirm-RunSucceeded -id $r.databaseId -name $r.workflowName
      }
    }
    else
    {
      $idle++
      if ($idle -ge 3) { return }
    }
    Start-Sleep 5
  }
  throw 'Timed out waiting for triggered runs to settle.'
}

# Resolve which tiers to run. All excludes Operator: it needs a human at the terminal.
$selected = @(
  if ($Kinds -contains 'All') { 'Unit', 'Integration', 'Acceptance' }
  $Kinds | Where-Object { $_ -ne 'All' }
) | Select-Object -Unique

if ($DoInstall)
{
  Write-Step 'Installing npm dependencies'
  Invoke-Checked 'npm' @('install')
  Write-Step 'Rust toolchain'
  Invoke-Checked 'rustup' @('show')
}

$needBuild = $DoBuild -or ($DoTest -and -not $SkipBuild) -or ($DoRun -and -not $SkipBuild)
if ($needBuild)
{
  Write-Step "Build ($Configuration)"
  Install-NodeModule
  if ($Configuration -eq 'release')
  {
    Invoke-TauriBuild -argv @('--no-bundle') -AppVersion $Version
  }
  else
  {
    if ($Version) { Write-Skip "version $Version (only release builds are stamped)" }
    Invoke-Checked 'npm' @('run', 'build')
    Invoke-Checked 'cargo' @('build', '--workspace')
  }
  Add-AppSignature
  if ($DoBuild -or ($DoTest -and ($selected -contains 'Acceptance' -or $selected -contains 'Operator'))) { Build-AcceptanceTool }
}

if ($DoTest)
{
  if ($selected -contains 'Unit')
  {
    Write-Step 'Unit tier (cargo test, vitest)'
    Invoke-UnitTest -filters (Split-List $UnitFilter) -TestScope $Scope
  }

  if ($selected -contains 'Integration')
  {
    Write-Step 'Integration tier (cargo test, real desktop session)'
    Invoke-IntegrationTest -filters (Split-List $IntegrationFilter)
  }

  if ($selected -contains 'Acceptance')
  {
    Write-Step 'Acceptance tier (cucumber-js, black-box)'
    Install-NodeModule
    Confirm-NoRunningApp
    $env:ACCEPTANCE_APP = Get-AppBinary
    $acceptancePaths = Split-List $AcceptancePaths
    $missingGrant = Get-MissingGrant
    if ($missingGrant) { Write-Skip "acceptance tier: $missingGrant" }
    elseif ($acceptancePaths.Count -gt 0)
    {
      # cucumber-js merges CLI paths with the config's paths, so narrowing needs a config override.
      $baseConfig = ConvertTo-Json -InputObject ([uri]::new("file://$((Resolve-Path 'cucumber.mjs').Path)")).AbsoluteUri -Compress
      $narrowConfig = Join-Path ([System.IO.Path]::GetTempPath()) "cucumber-narrow-$PID.mjs"
      $pathsJson = ConvertTo-Json -InputObject @($acceptancePaths | ForEach-Object { $spec = [regex]::Match($_, '^(.*?)((?::\d+)*)$'); (Resolve-Path $spec.Groups[1].Value).Path + $spec.Groups[2].Value }) -Compress
      Set-Content -Path $narrowConfig -Value "import base from $baseConfig; export default { ...base, paths: $pathsJson };"
      try { Invoke-Checked 'npx' @('cucumber-js', '--config', [System.IO.Path]::GetRelativePath((Get-Location).Path, $narrowConfig)) }
      finally { Remove-Item $narrowConfig -ErrorAction SilentlyContinue }
    }
    else { Invoke-Checked 'npx' @('cucumber-js') }
  }

  if ($selected -contains 'Operator')
  {
    Write-Step 'Operator tier (cucumber-js -p operator, attended)'
    Install-NodeModule
    Confirm-NoRunningApp
    $env:ACCEPTANCE_APP = Get-AppBinary
    Invoke-Checked 'npx' @('cucumber-js', '-p', 'operator')
  }
}

if ($DoPackage)
{
  if (-not ($IsMacOS -or $IsWindows)) { throw 'Packaging is supported on macOS and Windows only.' }
  $pkgVersion = if ($Version) { $Version } else { 'dev' }
  $platform = if ($IsMacOS) { 'macos-universal' } else { 'windows-x64' }
  $dist = Join-Path $PSScriptRoot 'dist'
  New-Item -ItemType Directory -Force -Path $dist | Out-Null
  $zip = Join-Path $dist "inspiring-overlay-$pkgVersion-$platform.zip"
  Remove-Item -LiteralPath $zip, "$zip.sha256" -ErrorAction SilentlyContinue

  Write-Step "Package $pkgVersion ($platform)"
  Install-NodeModule
  if ($IsMacOS)
  {
    Invoke-TauriBuild -argv @('--target', 'universal-apple-darwin', '--bundles', 'app') -AppVersion $Version
    $app = Join-Path (Get-TargetFolder) 'universal-apple-darwin/release/bundle/macos/Inspiring Overlay.app'
    Invoke-Checked 'ditto' @('-c', '-k', '--keepParent', $app, $zip)
  }
  else
  {
    Invoke-TauriBuild -argv @('--no-bundle') -AppVersion $Version
    Compress-Archive -LiteralPath (Join-Path (Get-TargetFolder) 'release/inspiring-overlay.exe') -DestinationPath $zip
  }

  if (-not (Test-Path -LiteralPath $zip)) { throw "Packaging wrote no $zip" }
  $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
  Set-Content -LiteralPath "$zip.sha256" -Value "$hash  $(Split-Path $zip -Leaf)`n" -NoNewline
  Write-Step "Wrote $zip"
}

if ($DoLint)
{
  # Prefer the pinned local prettier (reproducible in CI); fall back to a global one.
  $localPrettier = Join-Path $PSScriptRoot 'node_modules/prettier/bin/prettier.cjs'
  $prettier, $prettierArgs = if (Test-Path $localPrettier) { 'node', @($localPrettier) } else { 'prettier', @() }
  $psSettings = Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1'
  $psFiles = Get-ChildItem -Path $PSScriptRoot -Recurse -File -Filter *.ps1 |
    Where-Object { [System.IO.Path]::GetRelativePath($PSScriptRoot, $_.FullName) -notmatch '^(dist|node_modules|target|build)[\\/]' }

  if ($Fix)
  {
    Write-Step 'prettier (format docs in place)'
    Invoke-Checked $prettier ($prettierArgs + @('--write', '--log-level', 'warn', '.'))
    Write-Step 'cargo fmt (format in place)'
    Invoke-Checked 'cargo' @('fmt', '--all')
    Write-Step 'PSScriptAnalyzer (format in place)'
    $settings = Import-PowerShellDataFile -Path $psSettings
    foreach ($file in $psFiles)
    {
      $original = Get-Content -Raw -LiteralPath $file.FullName
      $formatted = Invoke-Formatter -ScriptDefinition $original -Settings $settings
      if ($formatted -ne $original)
      {
        [System.IO.File]::WriteAllText($file.FullName, $formatted)
      }
    }
  }

  if (-not $Fix -and $Scope -ne 'Platform')
  {
    Write-Step 'prettier (check docs)'
    Invoke-Checked $prettier ($prettierArgs + @('--check', '.'))
    Write-Step 'cargo fmt (check)'
    Invoke-Checked 'cargo' @('fmt', '--all', '--check')
    Write-Step 'tsc (type check)'
    Install-NodeModule
    Invoke-Checked 'npx' @('--no-install', 'tsc', '--noEmit')
    Write-Step 'PSScriptAnalyzer (lint)'
    $findings = Invoke-ScriptAnalyzerIsolated -Paths $psFiles.FullName -Settings $psSettings
    if ($findings)
    {
      $findings |
        Format-Table -AutoSize RuleName, Severity, @{ N = 'File'; E = { Split-Path $_.ScriptPath -Leaf } }, Line, Message |
        Out-String |
        Write-Host
      throw "PSScriptAnalyzer reported $(@($findings).Count) issue(s)."
    }

    # Workflow linting; CI runs actionlint as its own job, so mirror it here (prettier
    # only checks YAML formatting, not Actions semantics). No autofix, so check-only.
    $workflowFiles = @(Get-ChildItem -Path (Join-Path $PSScriptRoot '.github/workflows') -Filter *.yml -File -ErrorAction SilentlyContinue)
    if ($workflowFiles)
    {
      if (Get-Command actionlint -ErrorAction SilentlyContinue)
      {
        Write-Step 'actionlint (workflows)'
        Invoke-Checked 'actionlint' $workflowFiles.FullName
      }
      else { Write-Skip 'actionlint (not installed - brew install actionlint)' }
    }
  }

  if (-not $Fix -and $Scope -ne 'Portable')
  {
    Write-Step 'cargo clippy'
    Initialize-WebOutputFolder
    Invoke-Checked 'cargo' @('clippy', '--workspace', '--all-targets', '--', '-D', 'warnings')
  }
}

if ($DoRun)
{
  $binary = Get-AppBinary
  Write-Step "Run $binary $($RunArgs -join ' ')"
  # Piping makes PowerShell wait for a Windows GUI-subsystem binary and set $LASTEXITCODE.
  & $binary @RunArgs | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "$binary exited $LASTEXITCODE" }
}

# Cut a release candidate: dispatch prepare-rc.yml on main and watch it plus every
# run it triggers (the rc-branch prerelease, the bump PR CI) through to completion.
if ($DoPrepareRelease)
{
  Confirm-GhReady
  Confirm-OnMain
  Confirm-CleanAndSynced
  $baseline = Get-RunIdSet
  Write-Step "Dispatching prepare-rc.yml on main (major=$([bool]$Major))"
  $wfArgs = @('workflow', 'run', 'prepare-rc.yml', '--ref', 'main')
  if ($Major) { $wfArgs += @('-f', 'major=true') }
  Invoke-Checked 'gh' $wfArgs
  Wait-DispatchedRun -workflow 'prepare-rc.yml' -ref 'main' -baseline $baseline
  Wait-TriggeredRun -baseline $baseline
  Write-Step 'Pulling main (version bump landed remotely)'
  Invoke-Checked 'git' @('pull', '--ff-only', 'origin', 'main')
  Write-Step 'Prepare release complete.'
}

# Finalize the single outstanding rc/* branch: dispatch tag-rc.yml on it and watch it
# plus every run it triggers (the final release, the merge-back PR CI) to completion.
if ($DoFinalizeRelease)
{
  Confirm-GhReady
  Confirm-OnMain
  Confirm-CleanAndSynced
  $rcBranches = @(git ls-remote --heads origin 'refs/heads/rc/*' |
      ForEach-Object { ($_ -split '\s+')[1] -replace '^refs/heads/', '' })
  if ($rcBranches.Count -ne 1)
  {
    throw "Expected exactly one rc/* branch, found $($rcBranches.Count): $($rcBranches -join ', ')"
  }
  $rc = $rcBranches[0]
  $baseline = Get-RunIdSet
  Write-Step "Dispatching tag-rc.yml on $rc"
  Invoke-Checked 'gh' @('workflow', 'run', 'tag-rc.yml', '--ref', $rc)
  Wait-DispatchedRun -workflow 'tag-rc.yml' -ref $rc -baseline $baseline
  Wait-TriggeredRun -baseline $baseline
  Write-Step 'Pulling main (merge-back landed remotely)'
  Invoke-Checked 'git' @('pull', '--ff-only', 'origin', 'main')
  Write-Step 'Finalize release complete.'
}

if (-not ($DoInstall -or $DoBuild -or $DoTest -or $DoLint -or $DoPackage -or $DoRun -or $DoPrepareRelease -or $DoFinalizeRelease))
{
  Write-Host 'Nothing to do. Pass -DoInstall, -DoBuild, -DoTest, -DoLint, -DoPackage, -DoRun, -DoPrepareRelease, or -DoFinalizeRelease. See -? for help.' -ForegroundColor Yellow
}

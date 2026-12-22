#!/usr/bin/env pwsh
<#
.SYNOPSIS
  Build / test / lint / release entry point for inspiring-overlay.

.DESCRIPTION
  The three test tiers (see docs/testing.md) are selected with -Kinds:
    Unit         fast, isolated logic tests                     (TODO: wire to the stack's runner)
    Integration  adapters against the real external environment (TODO: wire to the stack's runner)
    Acceptance   cucumber-js driving the built app as a black box
  Narrow a tier with -UnitFilter / -IntegrationFilter (test filter names) and
  -AcceptancePaths (feature files or directories passed to cucumber-js). Each, when
  given, replaces that tier's default suites or feature paths.
  Operator runs the attended @operator scenarios (cucumber-js -p operator); it
  prompts a human at the terminal, so it is never part of All.

  Build (-DoBuild), Run (-DoRun), Package (-DoPackage) and the Unit/Integration tiers
  are stubs until the stack is chosen; they report "not configured" and succeed.
  Package must write every release artifact to dist/ - the Release workflow
  attaches everything there to the GitHub Release.

  Lint (-DoLint) covers code and docs:
    Docs       prettier (markdown, JSON, YAML incl. .github workflows, JS harness)
    PowerShell PSScriptAnalyzer
    Workflows  actionlint (check-only; skipped if not installed)
  Add -Fix to auto-format in place instead of only checking.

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
  Write-Step 'Installing npm dependencies (lint tooling, acceptance harness)'
  Invoke-Checked 'npm' @('install')
}

$needBuild = $DoBuild -or $DoPackage -or ($DoTest -and -not $SkipBuild) -or ($DoRun -and -not $SkipBuild)
if ($needBuild)
{
  # TODO: build with the stack's toolchain for $Configuration, stamping $Version when given.
  Write-Skip "build (-c $Configuration; not configured)"
}

if ($DoTest)
{
  if ($selected -contains 'Unit')
  {
    # TODO: run the unit suites, narrowed to $UnitFilter when given. Fail when a filter
    # matches no tests, rather than passing with zero tests run.
    $unitFilters = Split-List $UnitFilter
    Write-Skip "Unit tier (not configured) $($unitFilters -join ', ')"
  }

  if ($selected -contains 'Integration')
  {
    # TODO: run the integration suites, narrowed to $IntegrationFilter when given. Skip
    # (not fail) with a clear message when the environment they need is unavailable.
    $integrationFilters = Split-List $IntegrationFilter
    Write-Skip "Integration tier (not configured) $($integrationFilters -join ', ')"
  }

  if ($selected -contains 'Acceptance')
  {
    Write-Step 'Acceptance tier (cucumber-js, black-box)'
    if (-not (Test-Path 'node_modules')) { Invoke-Checked 'npm' @('install') }
    $acceptancePaths = Split-List $AcceptancePaths
    if ($acceptancePaths.Count -gt 0)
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
    if (-not (Test-Path 'node_modules')) { Invoke-Checked 'npm' @('install') }
    Invoke-Checked 'npx' @('cucumber-js', '-p', 'operator')
  }
}

if ($DoPackage)
{
  $pkgVersion = if ($Version) { $Version } else { 'dev' }
  $dist = Join-Path $PSScriptRoot 'dist'
  New-Item -ItemType Directory -Force -Path $dist | Out-Null
  # TODO: write the release artifacts for $pkgVersion to $dist.
  Write-Skip "package $pkgVersion (not configured)"
}

if ($DoLint)
{
  # Prefer the pinned local prettier (reproducible in CI); fall back to a global one.
  $localPrettier = Join-Path $PSScriptRoot 'node_modules/.bin/prettier'
  $prettier = if (Test-Path $localPrettier) { $localPrettier } else { 'prettier' }
  $psSettings = Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1'
  $psFiles = Get-ChildItem -Path $PSScriptRoot -Recurse -File -Filter *.ps1 |
    Where-Object { $_.FullName -notmatch '[\\/](dist|node_modules)[\\/]' }

  if ($Fix)
  {
    Write-Step 'prettier (format docs in place)'
    Invoke-Checked $prettier @('--write', '--log-level', 'warn', '.')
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
  else
  {
    Write-Step 'prettier (check docs)'
    Invoke-Checked $prettier @('--check', '.')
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
}

if ($DoRun)
{
  # TODO: launch the built app with $RunArgs.
  Write-Skip "run $($RunArgs -join ' ') (not configured)"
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

<#
.SYNOPSIS
Unpack one or more .adz adventures, regenerate library.json, and optionally commit, push, or open a PR.

.EXAMPLE
.\scripts\update-library.ps1 path\to\my-adventure.adz

.EXAMPLE
.\scripts\update-library.ps1 -Commit -Push *.adz

.EXAMPLE
.\scripts\update-library.ps1 -Pr path\to\my-adventure.adz

.EXAMPLE
.\scripts\update-library.ps1 -Rebuild
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)]
    [string[]]$Bundles = @(),
    [string]$Slug,
    [switch]$Rebuild,
    [switch]$NoPull,
    [switch]$Commit,
    [switch]$Push,
    [switch]$Pr,
    [string]$Message,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'

function Show-Usage {
    @"
Usage: .\scripts\update-library.ps1 [OPTIONS] [FILE.adz ...]

Unpack one or more .adz adventures, regenerate library.json, and optionally
commit, push, or open a Pull Request.

Options:
  -Slug NAME        Custom directory slug (only valid with a single .adz)
  -Rebuild          Only regenerate library.json (default if no .adz given)
  -NoPull           Skip 'git pull --ff-only' before updating
  -Commit           Stage only updated adventure folder(s) + library.json and commit
  -Push             Implies -Commit; push current branch to origin
  -Pr               Contributor PR mode (implies -Commit and -Push; creates a
                    feature branch if on main/master and opens/links a GitHub PR)
  -Message MSG      Custom commit message
  -Help             Show this help message and exit

Examples:
  .\scripts\update-library.ps1 path\to\my-adventure.adz
  .\scripts\update-library.ps1 -Commit -Push *.adz
  .\scripts\update-library.ps1 -Pr path\to\my-adventure.adz
  .\scripts\update-library.ps1 -Rebuild
"@
}

function Fail([string]$Text) {
    Write-Error "error: $Text"
    exit 1
}

function Test-NativeSuccess {
    param(
        [string]$Exe,
        [string[]]$Arguments
    )
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $Exe @Arguments *> $null
        return ($LASTEXITCODE -eq 0)
    }
    finally {
        $ErrorActionPreference = $prev
    }
}

function Invoke-NativeChecked {
    param(
        [string]$Exe,
        [string[]]$Arguments,
        [string]$ErrorMessage
    )
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) {
        Fail $ErrorMessage
    }
}

function Find-Python {
    $candidates = @(
        ,@('py', @('-3')),
        ,@('python', @()),
        ,@('python3', @())
    )
    foreach ($entry in $candidates) {
        $exe = $entry[0]
        $prefix = $entry[1]
        if (Get-Command $exe -ErrorAction SilentlyContinue) {
            $checkArgs = @()
            $checkArgs += $prefix
            $checkArgs += @('-c', 'import sys; raise SystemExit(0 if sys.version_info >= (3, 10) else 1)')
            if (Test-NativeSuccess -Exe $exe -Arguments $checkArgs) {
                return @{ Exe = $exe; Prefix = $prefix }
            }
        }
    }
    Fail 'Python 3.10+ is required (py -3, python, or python3 not found).'
}

function Get-GitHubCompareUrl {
    param(
        [string]$RemoteUrl,
        [string]$Branch
    )
    if ([string]::IsNullOrWhiteSpace($RemoteUrl)) {
        return $null
    }
    $repoPath = $null
    if ($RemoteUrl -match '^https?://github\.com/(.+)$') {
        $repoPath = $Matches[1]
    }
    elseif ($RemoteUrl -match '^git@github\.com:(.+)$') {
        $repoPath = $Matches[1]
    }
    elseif ($RemoteUrl -match '^ssh://git@github\.com/(.+)$') {
        $repoPath = $Matches[1]
    }
    if (-not $repoPath) {
        return $null
    }
    if ($repoPath.EndsWith('.git')) {
        $repoPath = $repoPath.Substring(0, $repoPath.Length - 4)
    }
    return "https://github.com/$repoPath/compare/main...$Branch`?expand=1"
}

if ($Help) {
    Show-Usage
    exit 0
}

if ($Pr) {
    $Push = $true
    $Commit = $true
}
elseif ($Push) {
    $Commit = $true
}

if ($Slug -and ($Bundles.Count -ne 1)) {
    Fail '-Slug can only be used with a single .adz file'
}

if ($Rebuild -and ($Bundles.Count -gt 0)) {
    Fail '-Rebuild cannot be combined with .adz files'
}

$pyInfo = Find-Python

$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$repoRoot = (& git -C $PSScriptRoot rev-parse --show-toplevel 2>$null)
$gitExit = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($gitExit -ne 0 -or [string]::IsNullOrWhiteSpace($repoRoot)) {
    Fail 'not inside a git repository'
}
$repoRoot = $repoRoot.Trim()

$resolvedBundles = @()
if ($Bundles.Count -gt 0) {
    foreach ($bundle in $Bundles) {
        $fullPath = [System.IO.Path]::GetFullPath((Join-Path (Get-Location).Path $bundle))
        if ([System.IO.Path]::IsPathRooted($bundle)) {
            $fullPath = [System.IO.Path]::GetFullPath($bundle)
        }
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            Fail "file not found: $bundle"
        }
        $resolvedBundles += $fullPath
    }
}
else {
    $Rebuild = $true
}

$reportFile = [System.IO.Path]::GetTempFileName()
Push-Location $repoRoot
try {
    if (-not $NoPull -or $Commit -or $Push -or $Pr) {
        $dirty = & git status --porcelain --untracked-files=no
        if ($LASTEXITCODE -ne 0) {
            Fail 'failed to inspect git status'
        }
        if ($dirty) {
            Fail 'tracked files have uncommitted changes. Commit, stash, or discard them first (or pass -NoPull without -Commit).'
        }
    }

    if (-not $NoPull) {
        if (Test-NativeSuccess -Exe 'git' -Arguments @('rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}')) {
            Write-Host 'Pulling latest changes (fast-forward only)...'
            Invoke-NativeChecked -Exe 'git' -Arguments @('pull', '--ff-only') -ErrorMessage 'git pull --ff-only failed'
        }
        else {
            Write-Host 'info: current branch has no upstream configured; skipping git pull.'
        }
    }

    $pyArgs = @()
    $pyArgs += $pyInfo.Prefix
    $pyArgs += @(
        (Join-Path 'scripts' 'add_adventure.py'),
        '--report-json',
        $reportFile
    )
    if ($Rebuild) {
        $pyArgs += '--rebuild'
    }
    if ($Slug) {
        $pyArgs += @('--slug', $Slug)
    }
    if ($resolvedBundles.Count -gt 0) {
        $pyArgs += $resolvedBundles
    }

    Invoke-NativeChecked -Exe $pyInfo.Exe -Arguments $pyArgs -ErrorMessage 'add_adventure.py failed'

    $report = Get-Content -LiteralPath $reportFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $slugs = @()
    foreach ($item in $report.adventures) {
        if ($slugs -notcontains $item.slug) {
            $slugs += $item.slug
        }
    }

    $commitMsg = $Message
    if ([string]::IsNullOrWhiteSpace($commitMsg)) {
        $items = @($report.adventures)
        if ($items.Count -eq 0) {
            $commitMsg = 'Rebuild library.json'
        }
        elseif ($items.Count -eq 1) {
            $it = $items[0]
            if ($it.action -eq 'added') {
                $commitMsg = "Add $($it.title) (v$($it.version))"
            }
            else {
                $commitMsg = "Update $($it.title) to v$($it.version)"
            }
        }
        else {
            $parts = @()
            foreach ($it in $items) {
                $parts += "$($it.title) v$($it.version)"
            }
            $commitMsg = "Update library ($($parts -join ', '))"
        }
    }

    Write-Host ''
    Write-Host 'Changed files (scoped):'
    $statusTargets = @('library.json') + $slugs
    & git status --short -- @statusTargets

    if (-not $Commit) {
        exit 0
    }

    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $currentBranch = (& git symbolic-ref --short HEAD 2>$null)
    $branchExit = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($branchExit -ne 0 -or [string]::IsNullOrWhiteSpace($currentBranch)) {
        Fail 'HEAD is detached; check out a branch before committing.'
    }
    $currentBranch = $currentBranch.Trim()

    if ($Pr -and (($currentBranch -eq 'main') -or ($currentBranch -eq 'master'))) {
        if ($slugs.Count -eq 1) {
            $targetBranch = "adventure/$($slugs[0])"
        }
        else {
            $targetBranch = 'update-library'
        }
        if (Test-NativeSuccess -Exe 'git' -Arguments @('show-ref', '--verify', '--quiet', "refs/heads/$targetBranch")) {
            Fail "branch '$targetBranch' already exists locally. Check it out or delete it first."
        }
        Write-Host "Creating PR branch: $targetBranch"
        Invoke-NativeChecked -Exe 'git' -Arguments @('checkout', '-b', $targetBranch) -ErrorMessage "failed to create branch $targetBranch"
        $currentBranch = $targetBranch
    }

    Invoke-NativeChecked -Exe 'git' -Arguments (@('add', '--', 'library.json') + $slugs) -ErrorMessage 'git add failed'

    if (Test-NativeSuccess -Exe 'git' -Arguments @('diff', '--cached', '--quiet')) {
        Write-Host 'No changes to commit.'
        exit 0
    }

    Invoke-NativeChecked -Exe 'git' -Arguments @('commit', '-m', $commitMsg) -ErrorMessage 'git commit failed'

    if ($Push) {
        Invoke-NativeChecked -Exe 'git' -Arguments @('push', '-u', 'origin', $currentBranch) -ErrorMessage 'git push failed'
    }

    if ($Pr) {
        $ghCmd = Get-Command 'gh' -ErrorAction SilentlyContinue
        if ($ghCmd -and (Test-NativeSuccess -Exe 'gh' -Arguments @('auth', 'status'))) {
            Invoke-NativeChecked -Exe 'gh' -Arguments @('pr', 'create', '--fill') -ErrorMessage 'gh pr create failed'
        }
        else {
            $prevEap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            $originUrl = (& git remote get-url origin 2>$null)
            $ErrorActionPreference = $prevEap
            if ($originUrl) {
                $originUrl = $originUrl.Trim()
            }
            $compareUrl = Get-GitHubCompareUrl -RemoteUrl $originUrl -Branch $currentBranch
            Write-Host ''
            if ($compareUrl) {
                Write-Host 'Open your Pull Request here:'
                Write-Host "  $compareUrl"
            }
            else {
                Write-Host "Push complete. Open a Pull Request from branch '$currentBranch' on GitHub."
            }
        }
    }
}
finally {
    Pop-Location
    if (Test-Path -LiteralPath $reportFile) {
        Remove-Item -LiteralPath $reportFile -Force -ErrorAction SilentlyContinue
    }
}

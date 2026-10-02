param(
    [Parameter(Mandatory = $true)][string]$Root,
    [ValidateSet('Update', 'Push')][string]$Mode = 'Update',
    [switch]$CommitChanges
)

$ErrorActionPreference = 'Stop'
$failures = 0
foreach ($directory in Get-ChildItem -LiteralPath $Root -Directory) {
    $repoPath = $directory.FullName
    if (-not (Test-Path -LiteralPath (Join-Path $repoPath '.git'))) { continue }
    Write-Host "`n=== $($directory.Name) ===" -ForegroundColor Cyan
    try {
        # Leave existing operations and lock files alone: another Git may own them.
        $gitPath = git -C $repoPath rev-parse --absolute-git-dir
        if ($LASTEXITCODE -ne 0) { throw 'Cannot locate the Git directory.' }
        if ((Test-Path -LiteralPath (Join-Path $gitPath 'index.lock')) -or
            (Test-Path -LiteralPath (Join-Path $gitPath 'MERGE_HEAD')) -or
            (Test-Path -LiteralPath (Join-Path $gitPath 'rebase-merge')) -or
            (Test-Path -LiteralPath (Join-Path $gitPath 'rebase-apply'))) {
            throw 'A Git operation is already active. Finish it first.'
        }
        $branch = git -C $repoPath symbolic-ref --quiet --short HEAD
        if ($LASTEXITCODE -ne 0) { throw 'Detached HEAD: select a branch manually.' }
        $dirty = git -C $repoPath status --porcelain
        if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect local changes.' }
        if ($dirty) {
            if ($Mode -ne 'Push' -or -not $CommitChanges) {
                Write-Warning 'Skipped: local changes were preserved. Commit them explicitly first.'
                continue
            }
            git -C $repoPath add --all
            if ($LASTEXITCODE -ne 0) { throw 'Staging failed.' }
            git -C $repoPath commit -m "Sync local changes ($(Get-Date -Format 'yyyy-MM-dd HH:mm'))"
            if ($LASTEXITCODE -ne 0) { throw 'Commit failed. Nothing was pushed.' }
        }
        $upstream = git -C $repoPath rev-parse --abbrev-ref '@{upstream}' 2>$null
        if ($LASTEXITCODE -ne 0) { throw 'No upstream branch. Configure tracking manually.' }
        git -C $repoPath fetch
        if ($LASTEXITCODE -ne 0) { throw 'Fetch failed. The local branch was preserved.' }
        git -C $repoPath merge --ff-only $upstream
        if ($LASTEXITCODE -ne 0) { throw 'Branches diverged. Resolve the difference manually.' }
        if ($Mode -eq 'Push') {
            git -C $repoPath push
            if ($LASTEXITCODE -ne 0) { throw 'Push failed.' }
        }
        Write-Host 'Done.' -ForegroundColor Green
    } catch {
        $failures++
        Write-Warning "$($directory.Name): $($_.Exception.Message)"
    }
}
if ($failures) { throw "$failures repositories need attention; no files were reset or deleted." }

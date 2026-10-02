param([string]$Root = (Join-Path $PSScriptRoot "..\nik1t00s"), [switch]$CommitChanges)
& (Join-Path $PSScriptRoot "sync_repos.ps1") -Root $Root -Mode Update -CommitChanges:$CommitChanges

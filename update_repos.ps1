[CmdletBinding(SupportsShouldProcess=$true)]
param([string]$Root=(Join-Path $PSScriptRoot '..\nik1t00s'),[switch]$CommitChanges)
$parameters=@{Root=$Root;Mode='Update';CommitChanges=$CommitChanges}
foreach ($key in @('WhatIf','Confirm')) { if ($PSBoundParameters.ContainsKey($key)) { $parameters[$key]=$PSBoundParameters[$key] } }
& (Join-Path $PSScriptRoot 'sync_repos.ps1') @parameters

[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='Medium')]
param(
    [Parameter(Mandatory=$true)][string]$Root,
    [ValidateSet('Update','Push')][string]$Mode='Update',
    [switch]$CommitChanges
)
$ErrorActionPreference='Stop'
if ($CommitChanges -and $Mode -ne 'Push') { throw '-CommitChanges применяется только в режиме Push.' }
if (-not (Test-Path -LiteralPath $Root -PathType Container)) { throw 'Папка проектов не найдена.' }

function Invoke-RepoGit {
    param([string]$Repo,[string[]]$Arguments,[switch]$AllowFailure)
    $previous=$ErrorActionPreference
    try {
        $ErrorActionPreference='Continue'
        $lines=& git --no-optional-locks --literal-pathspecs -c core.fsmonitor=false -c core.untrackedCache=false -c color.ui=false -c 'core.sshCommand=ssh -o BatchMode=yes' -C $Repo @Arguments 2>&1
        $resultCode=$LASTEXITCODE
    } finally { $ErrorActionPreference=$previous }
    $text=(@($lines) | Where-Object { $null -ne $_ } | ForEach-Object { $_.ToString() }) -join "`n"
    if ($resultCode -ne 0 -and -not $AllowFailure) {
        $text=$text -replace '(https?://)[^\s/@]+(?::[^\s/@]*)?@','$1'
        $text=$text -replace '((?:https?|ssh)://[^\s?#]+)[?#][^\s]*','$1'
        throw ('Git не завершил операцию. '+$text)
    }
    return [PSCustomObject]@{Code=$resultCode;Text=$text.Trim()}
}
function Assert-RepoIdle {
    param([string]$Repo)
    $gitDirectory=(Invoke-RepoGit -Repo $Repo -Arguments @('rev-parse','--absolute-git-dir')).Text
    $common=(Invoke-RepoGit -Repo $Repo -Arguments @('rev-parse','--git-common-dir')).Text
    if (-not [IO.Path]::IsPathRooted($common)) { $common=Join-Path $Repo $common }
    foreach ($directory in @($gitDirectory,$common) | Select-Object -Unique) {
        foreach ($marker in @('index.lock','HEAD.lock','shallow.lock','FETCH_HEAD.lock','packed-refs.lock','MERGE_HEAD','MERGE_AUTOSTASH','CHERRY_PICK_HEAD','REVERT_HEAD','BISECT_LOG','rebase-merge','rebase-apply','sequencer')) {
            if (Test-Path -LiteralPath (Join-Path $directory $marker)) { throw ('Git занят или операция не завершена: '+$marker) }
        }
    }
}
function Test-Remote {
    param([string]$Value)
    if (-not $Value -or $Value -match "[`r`n`0]") { return $false }
    return [IO.Path]::IsPathRooted($Value) -or $Value -match '^(https|ssh|file)://' -or $Value -match '^[\w.-]+@[\w.-]+:[^\s]+$'
}
function Find-Repositories {
    param([string]$Directory,[int]$Depth=0)
    $item=Get-Item -LiteralPath $Directory
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { return }
    if (Test-Path -LiteralPath (Join-Path $Directory '.git')) { return $Directory }
    if ($Depth -ge 4) { return }
    foreach ($child in Get-ChildItem -LiteralPath $Directory -Directory -ErrorAction SilentlyContinue) {
        if ($child.Name -in @('.git','node_modules','.venv','.build-env','venv','dist','dist-react','build','cache','results','.claude','.codex')) { continue }
        Find-Repositories -Directory $child.FullName -Depth ($Depth+1)
    }
}

$savedEnvironment=@{}
foreach ($key in @('GIT_TERMINAL_PROMPT','GCM_INTERACTIVE','SSH_ASKPASS_REQUIRE','GIT_OPTIONAL_LOCKS','GIT_DIR','GIT_WORK_TREE','GIT_INDEX_FILE','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_CONFIG_COUNT','GIT_CONFIG_PARAMETERS','GIT_NAMESPACE')) {
    $savedEnvironment[$key]=[Environment]::GetEnvironmentVariable($key,'Process')
}
try {
    foreach ($key in $savedEnvironment.Keys) { [Environment]::SetEnvironmentVariable($key,$null,'Process') }
    $env:GIT_TERMINAL_PROMPT='0'; $env:GCM_INTERACTIVE='Never'; $env:SSH_ASKPASS_REQUIRE='never'; $env:GIT_OPTIONAL_LOCKS='0'
    $repositories=@(Find-Repositories -Directory (Resolve-Path -LiteralPath $Root).Path)
    if ($repositories.Count -gt 120) { throw 'Найдено больше 120 репозиториев. Выберите меньшую папку.' }
    $failures=0; $skipped=0
    foreach ($repoPath in $repositories) {
        Write-Host ('Проект: '+(Split-Path $repoPath -Leaf)) -ForegroundColor Cyan
        try {
            Assert-RepoIdle -Repo $repoPath
            $branchResult=Invoke-RepoGit -Repo $repoPath -Arguments @('symbolic-ref','--quiet','--short','HEAD') -AllowFailure
            if ($branchResult.Code -ne 0) { throw 'Detached HEAD: выберите ветку в редакторе.' }
            $branch=$branchResult.Text
            $head=(Invoke-RepoGit -Repo $repoPath -Arguments @('rev-parse','--verify','HEAD')).Text
            $format='--format=%(upstream)%00%(upstream:remotename)%00%(upstream:remoteref)'
            $tracking=(Invoke-RepoGit -Repo $repoPath -Arguments @('for-each-ref',$format,('refs/heads/'+$branch))).Text.Split([char]0)
            if ($tracking.Length -ne 3 -or -not $tracking[0].StartsWith('refs/remotes/') -or $tracking[1] -eq '.' -or -not $tracking[2].StartsWith('refs/heads/')) { throw 'Настройте обычный upstream удалённой ветки перед синхронизацией.' }
            $upstream=$tracking[0]; $remote=$tracking[1]; $remoteRef=$tracking[2]
            $fetchUrl=(Invoke-RepoGit -Repo $repoPath -Arguments @('remote','get-url','--all',$remote)).Text
            $pushUrl=(Invoke-RepoGit -Repo $repoPath -Arguments @('remote','get-url','--push','--all',$remote)).Text
            if (-not (Test-Remote $fetchUrl) -or -not (Test-Remote $pushUrl)) { throw 'Нужен один адрес HTTPS, SSH или локальной папки.' }
            $dirty=(Invoke-RepoGit -Repo $repoPath -Arguments @('status','--porcelain=v1','-z','--untracked-files=all')).Text
            if ($dirty -and ($Mode -ne 'Push' -or -not $CommitChanges)) { $skipped++;Write-Warning 'Пропущен: локальные правки сохранены. Сначала завершите их в редакторе.';continue }
            $intent=if ($Mode -eq 'Update') { 'Получить сведения и обновить ветку только fast-forward' } elseif ($CommitChanges) { 'Добавить ВСЕ локальные изменения, создать коммит и отправить текущую ветку' } else { 'Получить сведения и отправить уже созданные коммиты текущей ветки' }
            if (-not $PSCmdlet.ShouldProcess($repoPath,$intent)) { continue }
            if ($dirty) {
                Invoke-RepoGit -Repo $repoPath -Arguments @('add','--all') | Out-Null
                $commitMessage='Sync local changes ('+(Get-Date -Format 'yyyy-MM-dd HH:mm')+')'
                Invoke-RepoGit -Repo $repoPath -Arguments @('commit','-m',$commitMessage) | Out-Null
                $head=(Invoke-RepoGit -Repo $repoPath -Arguments @('rev-parse','HEAD')).Text
            }
            Invoke-RepoGit -Repo $repoPath -Arguments @('fetch','--no-tags','--no-prune','--no-prune-tags','--no-recurse-submodules','--',$fetchUrl,($remoteRef+':'+$upstream)) | Out-Null
            Assert-RepoIdle -Repo $repoPath
            if ((Invoke-RepoGit -Repo $repoPath -Arguments @('symbolic-ref','--short','HEAD')).Text -ne $branch -or (Invoke-RepoGit -Repo $repoPath -Arguments @('rev-parse','HEAD')).Text -ne $head -or (Invoke-RepoGit -Repo $repoPath -Arguments @('status','--porcelain=v1','-z','--untracked-files=all')).Text) { throw 'Состояние изменилось во время проверки. Повторите после проверки проекта.' }
            $tip=(Invoke-RepoGit -Repo $repoPath -Arguments @('rev-parse','--verify',$upstream)).Text
            $counts=((Invoke-RepoGit -Repo $repoPath -Arguments @('rev-list','--left-right','--count',($head+'...'+$tip))).Text -split '\s+')
            $ahead=[int]$counts[0]; $behind=[int]$counts[1]
            if ($ahead -gt 0 -and $behind -gt 0) { throw 'Ветки разошлись. Требуется ручное решение.' }
            if ($Mode -eq 'Update' -and $behind -gt 0) {
                Invoke-RepoGit -Repo $repoPath -Arguments @('-c',('core.hooksPath='+[IO.Path]::Combine($PSScriptRoot,'no-hooks')),'-c','submodule.recurse=false','merge','--ff-only','--no-edit',$tip) | Out-Null
            } elseif ($Mode -eq 'Push') {
                if ($behind -gt 0) { throw 'Сначала обновите отстающую ветку отдельной командой Update.' }
                if ($ahead -gt 0) { Invoke-RepoGit -Repo $repoPath -Arguments @('push','--porcelain','--no-mirror','--no-force','--no-follow-tags','--recurse-submodules=no','--',$pushUrl,($head+':'+$remoteRef)) | Out-Null }
            }
            Write-Host 'Готово.' -ForegroundColor Green
        } catch { $failures++;Write-Warning $_.Exception.Message }
    }
    Write-Host ('Проверено проектов: '+$repositories.Count+'; пропущено с правками: '+$skipped+'; ошибок: '+$failures)
    if ($failures) { throw 'Некоторым проектам нужна ручная проверка. Файлы и lock-файлы не сбрасывались и не удалялись.' }
} finally {
    foreach ($key in $savedEnvironment.Keys) { [Environment]::SetEnvironmentVariable($key,$savedEnvironment[$key],'Process') }
}

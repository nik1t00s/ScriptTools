# Коммитит и пушит локальные изменения во всех репозиториях из папки nik1t00s.
# Безопасная логика: НИКОГДА не делает force push и не сбрасывает файлы.
# Если при слиянии с GitHub возникает конфликт - коммит остаётся локально,
# а сам merge отменяется, чтобы репозиторий не оставался в "битом" состоянии.
# В таком случае конфликт нужно разрешить вручную (см. инструкцию ниже).
#
# Запуск: открыть эту папку в терминале и выполнить .\push_changes.ps1

$root = $PSScriptRoot
$stamp = Get-Date -Format "yyyy-MM-dd HH:mm"

Get-ChildItem -Path $root -Directory | ForEach-Object {
    $name = $_.Name
    $repo = $_.FullName
    $gitDir = Join-Path $repo ".git"
    if (-not (Test-Path $gitDir)) { return }

    Write-Host "`n=== $name ===" -ForegroundColor Cyan
    Push-Location $repo

    # убираем зависшие .lock файлы от прерванных операций
    Get-ChildItem -Path $gitDir -Recurse -Filter "*.lock" -Force -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue

    git fetch origin | Out-Null

    $branch = git rev-parse --abbrev-ref HEAD 2>$null
    if (-not $branch -or $branch -eq "HEAD") {
        Write-Host "  Локальная копия пустая/битая - подтягиваю заново из origin" -ForegroundColor Yellow
        git checkout -B main origin/main
        Pop-Location
        return
    }

    # показываем и коммитим локальные изменения, если есть
    $dirty = git status --porcelain
    if ($dirty) {
        Write-Host "  Найдены локальные изменения:" -ForegroundColor Yellow
        $dirty | ForEach-Object { Write-Host "    $_" }
        git add -A
        git commit -m "Auto-sync local changes ($stamp)" | Out-Null
    }

    # если на GitHub есть коммиты, которых нет локально - вливаем их
    $behind = git rev-list --count "HEAD..origin/$branch" 2>$null
    if ($behind -and [int]$behind -gt 0) {
        git merge "origin/$branch" --no-edit
        if ($LASTEXITCODE -ne 0) {
            Write-Host "  КОНФЛИКТ при слиянии с GitHub! Merge отменён, изменения остались закоммичены локально." -ForegroundColor Red
            Write-Host "  Разрешите конфликт вручную: git merge origin/$branch, поправьте файлы, git add, git commit, git push." -ForegroundColor Red
            git merge --abort
            Pop-Location
            return
        }
    }

    # пушим, если есть что пушить
    $ahead = git rev-list --count "origin/$branch..HEAD" 2>$null
    if ($ahead -and [int]$ahead -gt 0) {
        git push origin $branch
        Write-Host "  Запушено ($ahead коммит(ов))." -ForegroundColor Green
    } else {
        Write-Host "  Нечего пушить, всё синхронизировано." -ForegroundColor Green
    }

    Pop-Location
}

Write-Host "`nГотово." -ForegroundColor Green

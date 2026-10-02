# Обновляет все репозитории из папки nik1t00s до последних версий с GitHub.
# Запускать в PowerShell (можно просто открыть эту папку в проводнике,
# ПКМ -> "Открыть в терминале", и выполнить: .\update_repos.ps1 )

$root = $PSScriptRoot

Get-ChildItem -Path $root -Directory | ForEach-Object {
    $name = $_.Name
    $repo = $_.FullName
    $gitDir = Join-Path $repo ".git"

    if (Test-Path $gitDir) {
        Write-Host "`n=== $name ===" -ForegroundColor Cyan

        # убираем "зависшие" .lock файлы от прерванных git-операций
        Get-ChildItem -Path $gitDir -Recurse -Filter "*.lock" -Force -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue

        # отключаем фоновое git maintenance (частая причина таких .lock файлов)
        git -C $repo config maintenance.auto false | Out-Null

        # сбрасываем локальные изменения (в основном это просто различия
        # в переносах строк CRLF/LF, а не реальная правка кода)
        git -C $repo reset --hard HEAD 2>$null | Out-Null

        git -C $repo fetch origin

        $branch = git -C $repo rev-parse --abbrev-ref HEAD 2>$null

        if (-not $branch -or $branch -eq "HEAD") {
            # локальная копия битая/пустая - пересоздаём ветку из origin
            git -C $repo checkout -B main origin/main
        } else {
            git -C $repo pull --ff-only
        }
    } else {
        Write-Host "`n=== $name (пропущено, не git-репозиторий) ===" -ForegroundColor Yellow
    }
}

Write-Host "`nГотово." -ForegroundColor Green

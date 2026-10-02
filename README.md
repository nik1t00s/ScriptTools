# ScriptTools

Безопасное обновление и отправка локальных Git-репозиториев из PowerShell.

```powershell
.\update_repos.ps1 -Root D:\Projects
.\push_changes.ps1 -Root D:\Projects
# Только при намерении закоммитить все локальные изменения:
.\push_changes.ps1 -Root D:\Projects -CommitChanges
```

Без `-Root` используется соседняя папка `nik1t00s`. Обновление пропускает
репозитории с локальными правками. Скрипты не сбрасывают файлы, не удаляют
Git lock-файлы, не пересоздают ветки и никогда не выполняют force push.
Расходящиеся ветки, detached HEAD и незавершённые операции требуют ручного решения.

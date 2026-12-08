@echo off
rem Weekly CampusKuyog database backup (Windows Task Scheduler runs this).
rem Saves a full copy to backups\ and appends the result to backups\backup-log.txt.
cd /d "%~dp0.."
if not exist backups mkdir backups
echo ==== %date% %time% >> backups\backup-log.txt
python tool\firestore_backup.py backup >> backups\backup-log.txt 2>&1
echo exit code %errorlevel% >> backups\backup-log.txt

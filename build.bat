@echo off
chcp 65001 >nul
rem Сборка игры: build\GasStationTogether.exe и установщик build\GasStationTogether_Setup_1.0.0.exe
cd /d "%~dp0"
if not exist build mkdir build

echo [1/3] Импорт ресурсов...
"tools\Godot_v4.7.2-stable_win64_console.exe" --path . --headless --import >nul 2>&1

echo [2/3] Экспорт GasStationTogether.exe...
"tools\Godot_v4.7.2-stable_win64_console.exe" --path . --headless --export-release "Windows Desktop" build/GasStationTogether.exe
if not exist "build\GasStationTogether.exe" (
	echo Ошибка: exe не собран. Нужны шаблоны экспорта Godot 4.7.2 в %%APPDATA%%\Godot\export_templates\4.7.2.stable
	pause
	exit /b 1
)

echo [3/3] Установщик...
"tools\InnoSetup\ISCC.exe" /Q "installer\GasStationTogether.iss"
if errorlevel 1 (
	echo Ошибка сборки установщика
	pause
	exit /b 1
)

echo.
echo Готово:
echo   build\GasStationTogether.exe              - игра одним файлом
echo   build\GasStationTogether_Setup_1.0.0.exe  - установщик
pause

@echo off
setlocal
cd /d "%~dp0.."
cargo build --release --target x86_64-pc-windows-msvc
if errorlevel 1 exit /b 1
if not exist dist mkdir dist
rc /nologo /I platform\windows /fo dist\mautrail.res platform\windows\mautrail.rc
if errorlevel 1 exit /b 1
cl /nologo /utf-8 /O2 /EHsc /std:c++17 /MD /Iinclude platform\windows\main.cpp dist\mautrail.res /link /SUBSYSTEM:WINDOWS /OUT:dist\MauTrail.exe target\x86_64-pc-windows-msvc\release\mautrail_core.lib user32.lib gdi32.lib shell32.lib comdlg32.lib advapi32.lib bcrypt.lib ws2_32.lib userenv.lib ntdll.lib kernel32.lib Synchronization.lib
if errorlevel 1 exit /b 1

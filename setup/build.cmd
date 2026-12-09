@echo off
rem Builds dist\HM_Setup.exe: HM's installer (setup\HMSetup.cs) with HM's code inside (override.cfg and hm\*).
rem Needs only Windows: the C# compiler of .NET Framework 4, which every Windows 10 / 11 has.
setlocal enabledelayedexpansion
cd /d "%~dp0.."
set "CSC=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
set RES="/resource:override.cfg,override.cfg"
for %%f in (hm\*) do set RES=!RES! "/resource:hm\%%~nxf,hm/%%~nxf"
if not exist dist mkdir dist
"%CSC%" /nologo /target:winexe /optimize+ /win32icon:hm\hm.ico /out:dist\HM_Setup.exe !RES! setup\HMSetup.cs
if errorlevel 1 exit /b 1
echo Built dist\HM_Setup.exe

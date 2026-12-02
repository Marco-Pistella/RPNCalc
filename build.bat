@echo off
rem SPDX-License-Identifier: MIT
rem Copyright (c) 2026 Marco Pistella
rem ============================================================================================
rem  build.bat - builds RPNCalc.dll (plug-in for Far Manager 3) with the MSYS2 toolchains,
rem              as small as possible. Run it from the Windows Command Prompt, in this folder.
rem
rem    build.bat            builds both versions
rem    build.bat x64        builds only the 64-bit version, into .\x64
rem    build.bat x86        builds only the 32-bit version, into .\X86
rem    build.bat noupx      (with or without x64/x86) skips the UPX packing step
rem    build.bat max        (with or without x64/x86) UPX also tries --ultra-brute: much slower, smallest DLL
rem    build.bat zip        (with or without the others) also creates RPNCalc-<version>.zip (for example RPNCalc-1.0.1.zip), with the
rem                         DLL folders that were built and the documentation and license files; needs tar.exe (Windows 10+)
rem
rem  Each output folder also receives RPNCalcEng.lng and RPNCalcEng.hlf, which Far looks for next
rem  to the DLL, so a folder is ready to be copied into Far's Plugins folder.
rem
rem  Toolchains (found automatically under the MSYS2 folder, usually C:\msys64):
rem    x64  clang64 (default), ucrt64 or mingw64: the one named by ENV64 (see below)
rem    x86  mingw32
rem    This script installs nothing. If MSYS2 is not found it prints where to download it
rem    (https://www.msys2.org) and asks to install it. If the toolchain of a DLL is not installed
rem    it prints the pacman command that installs it. In both cases the build stops.
rem
rem  CPU that the code of the plug-in is compiled for:
rem    x64  any x86-64 CPU (-march=x86-64).
rem    x86  i386 with x87 floating point, no MMX, no SSE (-march=i386). The i386 has no atomic
rem         instructions, so this DLL is linked with libatomic (-latomic) as well. The static runtime
rem         libraries of mingw32 use SSE2, so the DLL needs a CPU with SSE2.
rem
rem  Optional environment variables:
rem    MSYS2_ROOT   MSYS2 folder, when it is not C:\msys64 (or on another drive)
rem    ENV64        x64 environments to try, in order     (default: clang64; the others: ucrt64, mingw64)
rem    ENV32        x86 environments to try, in order     (default: mingw32)
rem    FARSDK       folder that contains Far's plugin.hpp, or its Headers.c subfolder (default: .\PluginSDK)
rem
rem  plugin.hpp: taken from this folder, from FARSDK or from Far's PluginSDK folder; if it is not
rem  found it is downloaded once (curl, official FarManager repository) into this folder.
rem
rem  Version: the build stops if the version in rpncalc.rc (VER_MAJOR ... VER_STRING) differs from the
rem  PLUGIN_VER_* values at the top of rpncalc.cpp. Uses the find.exe of Windows (not the one of MSYS2).
rem
rem  UPX: when upx.exe is found (PATH or MSYS2) the DLLs are packed with it (--best --lzma), which
rem  roughly halves their size; the size before and after is shown. Use "noupx" for a plain DLL.
rem  With "max" UPX also tries --ultra-brute: many more variants, much slower, and the smallest result
rem  that it finds. "max" and "noupx" cannot be used together.
rem ============================================================================================
setlocal EnableExtensions DisableDelayedExpansion
pushd "%~dp0"
if errorlevel 1 (
    echo ERROR: cannot change to the folder of build.bat.
    exit /b 1
)

rem Everything is taken from the folder of this script, and from nowhere else: the source files are named with
rem their full path.
set "HERE=%~dp0"
set "SRC=%HERE%rpncalc.cpp"
set "RCFILE=%HERE%rpncalc.rc"

rem ---- command line ----------------------------------------------------------------------------
set "DO64="
set "DO32="
set "USEUPX=1"
set "DOZIP="
set "UPXMAX="
:args
if "%~1"=="" goto args_done
if /i "%~1"=="x64"   set "DO64=1" & shift & goto args
if /i "%~1"=="x86"   set "DO32=1" & shift & goto args
if /i "%~1"=="noupx" set "USEUPX=0" & shift & goto args
if /i "%~1"=="max"   set "UPXMAX=1" & shift & goto args
if /i "%~1"=="zip"   set "DOZIP=1" & shift & goto args
goto usage
:args_done
if "%USEUPX%"=="0" if defined UPXMAX echo ERROR: "max" and "noupx" cannot be used together. & goto usage
if not defined DO64 if not defined DO32 set "DO64=1" & set "DO32=1"
if not defined ENV64 set "ENV64=clang64"
if not defined ENV32 set "ENV32=mingw32"

rem ---- source files and license ------------------------------------------------------------------
if not exist "%SRC%" echo ERROR: source file "%SRC%" not found. & goto fail
if not exist "%RCFILE%" echo ERROR: resource file "%RCFILE%" not found. & goto fail
rem the license file is LICENSE (or LICENSE.TXT)
set "LICFILE="
if exist "LICENSE" set "LICFILE=LICENSE"
if not defined LICFILE if exist "LICENSE.TXT" set "LICFILE=LICENSE.TXT"
if defined DOZIP if not defined LICFILE echo ERROR: file LICENSE not found, it is needed by the zip option. & goto fail
if defined DOZIP if not exist "CHANGELOG.TXT" echo ERROR: file CHANGELOG.TXT not found, it is needed by the zip option. & goto fail
echo Source: %SRC%

rem ---- version: rpncalc.rc must agree with the PLUGIN_VER_* values of rpncalc.cpp ---------------------
set "VERBAD="
for %%V in (MAJOR MINOR PATCH BUILD) do call :getver %%V
if defined VERBAD goto fail
rem the version shown (VER_STRING, the name of the zip): major.minor.patch (the build number is shown only if it is not 0)
set "VERSTR=%VER_MAJOR%.%VER_MINOR%.%VER_PATCH%"
if not "%VER_BUILD%"=="0" set "VERSTR=%VERSTR%.%VER_BUILD%"
set "RS="
for /f "tokens=1-3" %%M in ('%SystemRoot%\System32\find.exe "#define VER_STRING " "%RCFILE%"') do if "%%M"=="#define" set "RS=%%~O"
if not "%RS%"=="%VERSTR%" echo ERROR: VER_STRING in rpncalc.rc is "%RS%", expected "%VERSTR%". & goto fail

rem ---- Far Manager SDK header (plugin.hpp) -----------------------------------------------------
if not defined FARSDK set "FARSDK=.\PluginSDK"
set "SDKINC="
if exist "plugin.hpp" goto sdk_ok
if defined FARSDK if exist "%FARSDK%\plugin.hpp" set SDKINC=-I"%FARSDK%"
if not defined SDKINC if defined FARSDK if exist "%FARSDK%\Headers.c\plugin.hpp" set SDKINC=-I"%FARSDK%\Headers.c"
if defined SDKINC goto sdk_ok
for %%D in ("%ProgramFiles%" "%ProgramW6432%" "%ProgramFiles(x86)%") do if not defined SDKINC if exist "%%~D\Far Manager\PluginSDK\Headers.c\plugin.hpp" set SDKINC=-I"%%~D\Far Manager\PluginSDK\Headers.c"
if defined SDKINC goto sdk_ok
echo plugin.hpp not found: downloading it from the official Far Manager repository ...
curl.exe -fsSL -o plugin.hpp https://raw.githubusercontent.com/FarGroup/FarManager/master/plugins/common/unicode/plugin.hpp
if errorlevel 1 del "plugin.hpp" 2>nul & goto sdk_missing
findstr /c:"FARMANAGERVERSION_MAJOR" plugin.hpp >nul
if errorlevel 1 del "plugin.hpp" 2>nul & goto sdk_missing
goto sdk_ok
:sdk_missing
echo.
echo ERROR: Far Manager's plugin.hpp was not found and could not be downloaded.
echo        Copy it next to this file ^(it is in Far's PluginSDK folder, or in plugins\common\unicode
echo        of the FarManager repository^), or set FARSDK to the folder that contains it.
goto fail
:sdk_ok

rem ---- MSYS2 folder ------------------------------------------------------------------------------
rem MSYSWANT is the folder asked for with MSYS2_ROOT: it is named in the message if MSYS2 is not there.
set "MSYSWANT=%MSYS2_ROOT%"
if defined MSYS2_ROOT if exist "%MSYS2_ROOT%\usr\bin\bash.exe" goto msys_ok
set "MSYS2_ROOT="
for %%D in (C D E F G) do if not defined MSYS2_ROOT if exist "%%D:\msys64\usr\bin\bash.exe" set "MSYS2_ROOT=%%D:\msys64"
if defined MSYS2_ROOT goto msys_ok
for /f "tokens=2,*" %%A in ('reg query "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\MSYS2 64bit" /v InstallLocation 2^>nul ^| find "InstallLocation"') do set "MSYS2_ROOT=%%B"
if defined MSYS2_ROOT if exist "%MSYS2_ROOT%\usr\bin\bash.exe" goto msys_ok
goto msys_missing
:msys_ok

rem ---- build -----------------------------------------------------------------------------------
set "FAILED="
if defined DO64 call :build x64 "%ENV64%" x64
if defined DO64 if errorlevel 1 set "FAILED=1"
if defined DO32 call :build x86 "%ENV32%" X86
if defined DO32 if errorlevel 1 set "FAILED=1"
if exist obj rd /s /q obj
if defined FAILED goto fail
if defined DOZIP call :mkzip
if defined DOZIP if errorlevel 1 goto fail
echo.
echo Done.
popd
exit /b 0

:usage
echo Usage: build.bat [x64] [x86] [noupx] [max] [zip]
echo   no option  builds both versions
echo   x64        builds only the 64-bit DLL into .\x64
echo   x86        builds only the 32-bit DLL into .\X86
echo   noupx      does not pack the DLLs with UPX ^(UPX is used when upx.exe is found^)
echo   max        UPX also tries --ultra-brute: the smallest DLL, but much slower ^(not with noupx^)
echo   zip        also creates RPNCalc-^<version^>.zip ^(needs tar.exe, Windows 10 or later^)
echo   toolchains: x64 uses clang64, or the one named by ENV64 ^(ucrt64 or mingw64^); x86 uses mingw32
popd
exit /b 1

:fail
echo.
echo Build failed.
popd
exit /b 1

rem ---- :msys_missing  MSYS2 was not found: says where to download it and to install it, nothing more ---------
:msys_missing
echo.
echo ERROR: MSYS2 was not found. It provides the toolchains that build the DLL.
echo        Download it from https://www.msys2.org and install it, then run build.bat again.
echo        build.bat looks for it in C:\msys64 ^(the folder proposed by the installer^); if you install it
echo        in another folder, set MSYS2_ROOT to that folder.
if defined MSYSWANT echo        MSYS2_ROOT is set to "%MSYSWANT%", but MSYS2 is not in that folder.
goto fail

rem ---- :build  arch, environments to try, output folder ------------------------------------------------
:build
setlocal
set "ARCH=%~1"
set "OUT=%~3"
set "BIN="
set "ENVNAME="
for %%E in (%~2) do call :probe %%E
if defined BIN goto have_cc
call :howinstall "%~2"
exit /b 1
:have_cc
call :envinfo %ENVNAME%
set "PATH=%BIN%;%PATH%"
rem the CPU that the code of the plug-in is compiled for: any x86-64 CPU, or an i386 with an FPU (x87, no MMX, no SSE)
set "CPUOPT=-march=x86-64 -mtune=generic"
set "CPUTXT=any x86-64 CPU"
if /i "%ARCH%"=="x86" set "CPUOPT=-march=i386 -mtune=generic -mfpmath=387 -mno-sse -mno-mmx"
if /i "%ARCH%"=="x86" set "CPUTXT=i386 or later CPU with an FPU, x87 floating point, no MMX, no SSE"
if not exist obj mkdir obj
if not exist "%OUT%" mkdir "%OUT%"
set "CCVER="
for /f "delims=" %%V in ('%CXXNAME% --version 2^>^&1') do if not defined CCVER set "CCVER=%%V"
if not defined CCVER set "CCVER=cannot run %CXXNAME%"
echo.
echo [%ARCH%] using %ENVNAME% - %BIN%
echo [%ARCH%] compiler: %CCVER%
echo [%ARCH%] code compiled for: %CPUTXT%
rem the i386 has no atomic instructions: GCC calls the functions of libatomic for the atomic operations of the C++ library
rem (the reference counts of shared_ptr), so libatomic is linked in
if /i "%ARCH%"=="x86" call :atomiclib
if not exist "%BIN%\%RCNAME%" echo [%ARCH%] ERROR: %RCNAME% not found in %BIN%. & exit /b 1
"%BIN%\%RCNAME%" -O coff -I. -i "%RCFILE%" -o "obj\res_%ARCH%.o"
if errorlevel 1 exit /b 1
if exist "%OUT%\RPNCalc.dll" del /q "%OUT%\RPNCalc.dll" 2>&1
if exist "%OUT%\RPNCalc.dll" echo [%ARCH%] ERROR: cannot delete %OUT%\RPNCalc.dll, it is probably in use: close Far, or any program that loaded it. & exit /b 1
call :cc ""
if not errorlevel 1 goto built
if /i "%CXXNAME%"=="clang++.exe" goto compile_failed
echo.
echo [%ARCH%] build failed: retrying with the standard libstdc++ exception helpers ...
call :cc "-DRPN_KEEP_FUNCTEXCEPT"
if not errorlevel 1 goto built
:compile_failed
echo.
echo [%ARCH%] ERROR: %CXXNAME% failed with error code %CCRC%, so the %ARCH% DLL cannot be built. The messages of the compiler are above.
exit /b 1
:built
call :chkexp
if errorlevel 1 exit /b 1
if "%USEUPX%"=="0" goto copy_files
set "UPXEXE="
for %%P in ("%BIN%" "%MSYS2_ROOT%\clang64\bin" "%MSYS2_ROOT%\ucrt64\bin" "%MSYS2_ROOT%\mingw64\bin" "%MSYS2_ROOT%\mingw32\bin" "%MSYS2_ROOT%\usr\bin") do if not defined UPXEXE if exist "%%~P\upx.exe" set "UPXEXE=%%~P\upx.exe"
if not defined UPXEXE for %%U in (upx.exe) do if not "%%~$PATH:U"=="" set "UPXEXE=%%~$PATH:U"
if not defined UPXEXE goto no_upx
set "UPXOPT=--best --lzma"
if defined UPXMAX set "UPXOPT=--best --ultra-brute --lzma"
if defined UPXMAX echo [%ARCH%] packing with UPX %UPXOPT%, this can take a long time ...
for %%F in ("%OUT%\RPNCalc.dll") do set "SIZE0=%%~zF"
"%UPXEXE%" %UPXOPT% -q "%OUT%\RPNCalc.dll"
if not "%errorlevel%"=="0" echo [%ARCH%] warning: UPX failed, the DLL is left unpacked. & goto copy_files
for %%F in ("%OUT%\RPNCalc.dll") do echo [%ARCH%] UPX: %SIZE0% bytes before, %%~zF bytes after.
goto copy_files
:no_upx
set "UPXPKG=mingw-w64-ucrt-x86_64-upx"
if /i "%ENVNAME%"=="clang64" set "UPXPKG=mingw-w64-clang-x86_64-upx"
if /i "%ENVNAME%"=="mingw64" set "UPXPKG=mingw-w64-x86_64-upx"
if /i "%ENVNAME%"=="mingw32" set "UPXPKG=mingw-w64-i686-upx"
echo [%ARCH%] note: UPX not found, the DLL is not packed ^(smaller with UPX: pacman -S --needed %UPXPKG%^).
:copy_files
copy /y "RPNCalcEng.lng" "%OUT%\" >nul
if errorlevel 1 exit /b 1
copy /y "RPNCalcEng.hlf" "%OUT%\" >nul
if errorlevel 1 exit /b 1
for %%F in ("%OUT%\RPNCalc.dll") do echo [%ARCH%] %%~fF - %%~zF bytes
exit /b 0

rem ---- :probe  environment name: takes it as the toolchain folder if it has the compiler -----------------
:probe
if defined BIN exit /b 0
call :envinfo %1
if exist "%MSYS2_ROOT%\%~1\bin\%CXXNAME%" set "BIN=%MSYS2_ROOT%\%~1\bin"
if defined BIN set "ENVNAME=%~1"
exit /b 0

rem ---- :envinfo  environment name: sets what depends on the toolchain ----------------------------------------
rem   CXXNAME  the C++ compiler        RCNAME   the resource compiler       OBJNAME  the objdump
rem   LINKOPT  the static link options WARNOPT  an extra warning option (clang only)
rem   TCPKG    the pacman package that installs the toolchain (empty if not known)   TCNOTE  a note about it
:envinfo
set "CXXNAME=g++.exe"
set "RCNAME=windres.exe"
set "OBJNAME=objdump.exe"
set "LINKOPT=-static -static-libgcc -static-libstdc++"
set "WARNOPT="
set "TCPKG="
set "TCNOTE="
if /i "%~1"=="mingw64" set "TCPKG=mingw-w64-x86_64-toolchain" & set "TCNOTE=msvcrt runtime, smallest DLL; deprecated by MSYS2"
if /i "%~1"=="ucrt64" set "TCPKG=mingw-w64-ucrt-x86_64-toolchain" & set "TCNOTE=UCRT runtime: Windows 10, or Windows 7/8.1 with the UCRT update"
if /i "%~1"=="mingw32" set "TCPKG=mingw-w64-i686-toolchain" & set "TCNOTE=32 bit, msvcrt runtime; MSYS2 is phasing out the 32 bit packages"
if /i "%~1"=="clang64" set "CXXNAME=clang++.exe" & set "RCNAME=llvm-windres.exe" & set "OBJNAME=llvm-objdump.exe" & set "LINKOPT=-static" & set "WARNOPT=-Wno-dll-attribute-on-redeclaration" & set "TCPKG=mingw-w64-clang-x86_64-toolchain" & set "TCNOTE=LLVM, UCRT runtime: Windows 10, or Windows 7/8.1 with the UCRT update"
exit /b 0

rem ---- :howinstall  environments tried: no toolchain was found, says how to install one ---------------------
rem Prints the pacman command of each environment that was tried. Nothing is installed by this script.
:howinstall
echo.
echo [%ARCH%] ERROR: the toolchain is not installed in %MSYS2_ROOT% ^(environments tried: %~1^), so the %ARCH% DLL cannot be built.
echo [%ARCH%] To install it, run the pacman command below in an MSYS2 shell ^(Start menu, MSYS2^) or from this
echo [%ARCH%] Command Prompt, and then run build.bat again:
for %%E in (%~1) do call :showinstall %%E
echo.
echo [%ARCH%] If pacman fails, update MSYS2 first: in an MSYS2 shell run  pacman -Syu  ^(again, until nothing is left
echo [%ARCH%] to update^).
if /i "%ARCH%"=="x64" echo [%ARCH%] To build with another 64-bit toolchain set ENV64 first, for example  set ENV64=ucrt64  ^(clang64, ucrt64 or mingw64^).
exit /b 0

rem ---- :showinstall  environment name: shows the pacman command that installs its toolchain ------------------
:showinstall
call :envinfo %1
echo.
if not defined TCPKG echo [%ARCH%]   %~1: no package is known for this environment, install its g++ from an MSYS2 shell. & exit /b 0
echo [%ARCH%]   %~1  -  %TCNOTE%
echo [%ARCH%]       pacman -S --needed %TCPKG%
echo [%ARCH%]       "%MSYS2_ROOT%\usr\bin\bash.exe" -lc "pacman -S --needed %TCPKG%"
exit /b 0

rem ---- :atomiclib  adds libatomic to the link options, when the compiler finds libatomic.a --------------------
rem The compiler prints the full path of the file when it finds it, and the bare name when it does not. Its answer goes
rem to a file in .\obj, which is then read.
:atomiclib
set "ATOMLIB="
"%BIN%\%CXXNAME%" -print-file-name=libatomic.a > "obj\atomlib.txt" 2>nul
for /f "usebackq delims=" %%L in ("obj\atomlib.txt") do set "ATOMLIB=%%L"
if defined ATOMLIB if /i not "%ATOMLIB%"=="libatomic.a" set "LINKOPT=%LINKOPT% -latomic" & exit /b 0
echo [%ARCH%] note: libatomic.a was not found, so the link may fail: install the toolchain again with pacman -S --needed %TCPKG%
exit /b 0

rem ---- :cc  extra compiler flags: compiles and links the DLL ---------------------------------------------------
rem The messages of the compiler (both streams) go to a file in .\obj, which is then shown with type.
:cc
"%BIN%\%CXXNAME%" -std=c++17 -Os -Wall -Wextra -fno-ident -ffunction-sections -fdata-sections %CPUOPT% %WARNOPT% -I. %SDKINC% %~1 "%SRC%" "obj\res_%ARCH%.o" -shared %LINKOPT% -s -Wl,--gc-sections -Wl,--kill-at -o "%OUT%\RPNCalc.dll" > "obj\cc_%ARCH%.log" 2>&1
set "CCRC=%errorlevel%"
type "obj\cc_%ARCH%.log"
exit /b %CCRC%

rem ---- :chkexp  checks that the DLL exports the four plug-in entry points with undecorated names -----------
rem The name must be in the listing of objdump and must not be followed by an at sign, which marks a decorated stdcall
rem name (missing --kill-at). The name is searched as plain text, with no end of line anchor, so the check does not
rem depend on the way the objdump of the toolchain ends its lines.
:chkexp
if not exist "%BIN%\%OBJNAME%" exit /b 0
for %%X in (GetGlobalInfoW SetStartupInfoW GetPluginInfoW OpenW) do "%BIN%\%OBJNAME%" -p "%OUT%\RPNCalc.dll" | findstr /c:"%%X" | findstr /v /c:"%%X@" >nul || (echo [%ARCH%] ERROR: export %%X not found in the DLL ^(check --kill-at^) & exit /b 1)
exit /b 0

rem ---- :getver  part (MAJOR, MINOR, PATCH, BUILD): reads it from rpncalc.cpp and rpncalc.rc, checks they agree ---
:getver
set "CV="
set "RV="
for /f "tokens=1-3" %%M in ('%SystemRoot%\System32\find.exe "#define PLUGIN_VER_%1 " "%SRC%"') do if "%%M"=="#define" set "CV=%%O"
for /f "tokens=1-3" %%M in ('%SystemRoot%\System32\find.exe "#define VER_%1 " "%RCFILE%"') do if "%%M"=="#define" set "RV=%%O"
if not defined CV echo ERROR: PLUGIN_VER_%1 not found in rpncalc.cpp. & set "VERBAD=1"
if not defined RV echo ERROR: VER_%1 not found in rpncalc.rc. & set "VERBAD=1"
if defined CV if defined RV if not "%CV%"=="%RV%" echo ERROR: version %1 differs: rpncalc.cpp has %CV%, rpncalc.rc has %RV%. & set "VERBAD=1"
set "VER_%1=%CV%"
exit /b 0

rem ---- :mkzip  creates RPNCalc-<version>.zip with the folders that were built, the documentation and the license -------
:mkzip
setlocal
set "ZIPLIST=RPNCalc.txt CHANGELOG.TXT %LICFILE%"
if defined DO64 set "ZIPLIST=%ZIPLIST% x64"
if defined DO32 set "ZIPLIST=%ZIPLIST% X86"
set "ZIPFILE=RPNCalc-%VERSTR%.zip"
if exist "%ZIPFILE%" del /q "%ZIPFILE%"
tar.exe -a -c -f "%ZIPFILE%" %ZIPLIST%
if errorlevel 1 echo ERROR: tar.exe could not create %ZIPFILE%. & exit /b 1
for %%F in ("%ZIPFILE%") do echo %%~fF - %%~zF bytes
exit /b 0

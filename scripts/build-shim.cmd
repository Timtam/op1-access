@echo off
:: build-shim.cmd
::
:: Builds Prism (static library, via CMake) and OP1AccessShim.dll, which links
:: Prism in, then deploys the shim to the game's ue4ss\Mods\OP1Access\Scripts folder.
::
:: Dependencies live in tools\ (gitignored; scripts\fetch-deps.ps1 fetches them).
:: Set OP1_TOOLS to use a tools folder elsewhere, e.g. the main checkout's when
:: building from a worktree.
::
:: --no-deploy builds only (CI, release packages): no copy into the game.

setlocal enabledelayedexpansion

set NO_DEPLOY=
if /I "%~1"=="--no-deploy" set NO_DEPLOY=1

set REPO=%~dp0..
if not defined OP1_TOOLS set "OP1_TOOLS=%REPO%\tools"
set LUASRC=%OP1_TOOLS%\ue4ss-src\deps\first\LuaRaw\src
set LUAINC=%OP1_TOOLS%\ue4ss-src\deps\first\LuaRaw\include
set PRISM_SRC=%OP1_TOOLS%\prism-src
:: Prism is pinned to a commit; bump it here and in the fetch hint below.
set PRISM_REF=a5fec84e3409cc466a98dfef77b1ea1eeb18aaa8
set BUILD=%REPO%\build\shim
set PRISM_BUILD=%REPO%\build\prism
set MINHOOK=%OP1_TOOLS%\minhook
set STEAMAUDIO=%OP1_TOOLS%\steamaudio
set MINIAUDIO=%OP1_TOOLS%\miniaudio
set SHIM_OUT=%BUILD%\OP1AccessShim.dll
:: Win64 (game exe dir) -- phonon.dll must live here so the shim's implicit
:: dependency on it resolves at load time (Scripts\ is NOT on the DLL search path).
if not defined GAME_BIN set "GAME_BIN=C:\Program Files (x86)\Steam\steamapps\common\OCTOPATH TRAVELER\Octopath_Traveler\Binaries\Win64"
:: UE4SS 4 keeps its mods in Win64\ue4ss\Mods.
set "GAME_MODS=%GAME_BIN%\ue4ss\Mods\OP1Access"

if not exist "%LUASRC%\lapi.c" (
    echo [build] LuaRaw sources not found at "%LUASRC%". Run the UE4SS source clone first.
    exit /b 1
)
if not exist "%PRISM_SRC%\include\prism.h" (
    echo [build] Prism not found at "%PRISM_SRC%". Fetch it:
    echo         git clone https://github.com/ethindp/prism tools\prism-src
    echo         git -C tools\prism-src checkout %PRISM_REF%
    exit /b 1
)
if not exist "%MINHOOK%\src\hook.c" (
    echo [build] MinHook not found at "%MINHOOK%". Fetch it:
    echo         git clone --depth 1 https://github.com/TsudaKageyu/minhook tools\minhook
    exit /b 1
)
if not exist "%STEAMAUDIO%\lib\windows-x64\phonon.lib" (
    echo [build] Steam Audio SDK not found at "%STEAMAUDIO%". Fetch steamaudio_4.8.1.zip from
    echo         github.com/ValveSoftware/steam-audio/releases and copy its include\ and
    echo         lib\windows-x64\ into tools\steamaudio\.
    exit /b 1
)
if not exist "%MINIAUDIO%\miniaudio.h" (
    echo [build] miniaudio.h not found at "%MINIAUDIO%". Fetch it from
    echo         raw.githubusercontent.com/mackron/miniaudio/master/miniaudio.h
    exit /b 1
)

set VSWHERE=C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe
if not exist "%VSWHERE%" (
    echo [build] vswhere.exe not found.
    exit /b 1
)
for /f "usebackq tokens=*" %%i in (`"%VSWHERE%" -latest -property installationPath`) do set VSPATH=%%i
if "%VSPATH%"=="" (
    echo [build] vswhere reported no VS installation.
    exit /b 1
)
echo [build] Using VS at: %VSPATH%

call "%VSPATH%\VC\Auxiliary\Build\vcvars64.bat" >nul
if errorlevel 1 (
    echo [build] vcvars64 failed.
    exit /b 1
)
:: Visual Studio ships CMake and Ninja; vcvars64 puts both on PATH.
where cmake >nul 2>&1 || (
    echo [build] cmake not found. Install the "C++ CMake tools for Windows" VS component.
    exit /b 1
)

if not exist "%BUILD%" mkdir "%BUILD%"
if not exist "%BUILD%\shim_obj" mkdir "%BUILD%\shim_obj"

:: ---------------------------------------------------------------------
:: Step 1: Build Prism as a static library. /MD (MultiThreadedDLL) to match
:: the shim -- Prism defaults to the static CRT. Prism needs C++23 and
:: bundles all of its dependencies, so no network access is needed.
:: ---------------------------------------------------------------------
echo [build] Building Prism (static)...
cmake -S "%PRISM_SRC%" -B "%PRISM_BUILD%" -G Ninja ^
   -DCMAKE_BUILD_TYPE=Release ^
   -DBUILD_SHARED_LIBS=OFF ^
   -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreadedDLL ^
   -DPRISM_IPO=OFF ^
   -DPRISM_ENABLE_GDK_SPEECH_BACKEND=OFF >"%PRISM_BUILD%-configure.log" 2>&1
if errorlevel 1 (
    type "%PRISM_BUILD%-configure.log"
    echo [build] Prism configure failed.
    exit /b 1
)
findstr /C:"Prism backends:" "%PRISM_BUILD%-configure.log"
cmake --build "%PRISM_BUILD%" --target prism
if errorlevel 1 (
    echo [build] Prism build failed.
    exit /b 1
)
echo [build] Built %PRISM_BUILD%\prism.lib

:: ---------------------------------------------------------------------
:: Step 2: Build OP1AccessShim.dll (statically links Lua and Prism).
:: /WHOLEARCHIVE keeps every Prism backend: each one registers itself and
:: nothing references it directly (Prism's own CMake package does the same).
:: ---------------------------------------------------------------------
echo [build] Compiling OP1AccessShim.dll...
pushd "%BUILD%\shim_obj"

set LUASRCS=
for %%F in (lapi.c lauxlib.c lbaselib.c lcode.c lcorolib.c lctype.c ldblib.c ldebug.c ^
            ldo.c ldump.c lfunc.c lgc.c linit.c liolib.c llex.c lmathlib.c lmem.c ^
            loadlib.c lobject.c lopcodes.c loslib.c lparser.c lstate.c lstring.c ^
            lstrlib.c ltable.c ltablib.c ltm.c luauser.c lundump.c lutf8lib.c lvm.c lzio.c) do (
    set LUASRCS=!LUASRCS! "%LUASRC%\%%F"
)

cl /nologo /MD /O2 /EHsc /std:c++20 /DPRISM_STATIC ^
   /I"%LUAINC%" /I"%LUASRC%" /I"%MINHOOK%\include" /I"%MINHOOK%\src\hde" ^
   /I"%STEAMAUDIO%\include" /I"%MINIAUDIO%" ^
   /I"%PRISM_SRC%\include" /I"%PRISM_BUILD%\generated\include" ^
   "%REPO%\src\Shim.cpp" "%REPO%\src\Speech.cpp" "%REPO%\src\SpatialAudio.cpp" %LUASRCS% ^
   "%MINHOOK%\src\buffer.c" "%MINHOOK%\src\hook.c" "%MINHOOK%\src\trampoline.c" ^
   "%MINHOOK%\src\hde\hde32.c" "%MINHOOK%\src\hde\hde64.c" ^
   /link /DLL ^
   /OUT:"%SHIM_OUT%" ^
   /IMPLIB:"%BUILD%\OP1AccessShim.lib" ^
   /WHOLEARCHIVE:"%PRISM_BUILD%\prism.lib" ^
   advapi32.lib user32.lib gdi32.lib ole32.lib oleaut32.lib uuid.lib shell32.lib ^
   onecore.lib runtimeobject.lib uiautomationcore.lib rpcrt4.lib xaudio2.lib powrprof.lib ^
   winhttp.lib "%STEAMAUDIO%\lib\windows-x64\phonon.lib"

if errorlevel 1 (
    echo [build] Shim build failed.
    popd
    exit /b 1
)
echo [build] Built %SHIM_OUT%

:: luac from the same Lua objects: main.lua must at least compile (UE4SS only says so in its
:: log when the game starts).
set LUAOBJS=
for %%F in (%LUASRCS%) do set LUAOBJS=!LUAOBJS! "%%~nF.obj"
cl /nologo /MD /O2 /I"%LUAINC%" /I"%LUASRC%" "%LUASRC%\luac.c" %LUAOBJS% /Fe:"%BUILD%\luac.exe" >"%BUILD%\luac-build.log" 2>&1
if errorlevel 1 (
    type "%BUILD%\luac-build.log"
    echo [build] luac build failed.
    popd
    exit /b 1
)
:: and lua.exe, for the mod's unit tests in tests\lua
cl /nologo /MD /O2 /I"%LUAINC%" /I"%LUASRC%" "%LUASRC%\lua.c" %LUAOBJS% /Fe:"%BUILD%\lua.exe" >"%BUILD%\lua-build.log" 2>&1
if errorlevel 1 (
    type "%BUILD%\lua-build.log"
    echo [build] lua build failed.
    popd
    exit /b 1
)
:: The radar's reverb (src\Reverb.h) on its own: decay times, stability, its level.
cl /nologo /O2 /EHsc /std:c++20 "%REPO%\tests\cpp\reverb_test.cpp" /Fe:"%BUILD%\reverb_test.exe" >"%BUILD%\reverb-test-build.log" 2>&1
if errorlevel 1 (
    type "%BUILD%\reverb-test-build.log"
    echo [build] reverb test build failed.
    popd
    exit /b 1
)
"%BUILD%\reverb_test.exe" >"%BUILD%\reverb-test.log" 2>&1
if errorlevel 1 (
    type "%BUILD%\reverb-test.log"
    echo [build] The reverb test failed.
    popd
    exit /b 1
)
echo [build] Reverb test passed.
:: Which keys a typed search keeps from the game (src\TypeKeys.h).
cl /nologo /O2 /EHsc /std:c++20 "%REPO%\tests\cpp\type_keys_test.cpp" /Fe:"%BUILD%\type_keys_test.exe" >"%BUILD%\type-keys-test-build.log" 2>&1
if errorlevel 1 (
    type "%BUILD%\type-keys-test-build.log"
    echo [build] type keys test build failed.
    popd
    exit /b 1
)
"%BUILD%\type_keys_test.exe" >"%BUILD%\type-keys-test.log" 2>&1
if errorlevel 1 (
    type "%BUILD%\type-keys-test.log"
    echo [build] The type keys test failed.
    popd
    exit /b 1
)
echo [build] Type keys test passed.
:: The radar as you hear it: the shim's own renderer into memory (no sound device), with the
:: levels main.lua sets and the sounds the mod ships: the walls' loops.
cl /nologo /O2 /EHsc /std:c++20 /I"%STEAMAUDIO%\include" /I"%MINIAUDIO%" "%REPO%\tests\cpp\radar_render_test.cpp" /Fe:"%BUILD%\radar_render_test.exe" ^
   /link "%STEAMAUDIO%\lib\windows-x64\phonon.lib" user32.lib ole32.lib advapi32.lib >"%BUILD%\radar-render-test-build.log" 2>&1
if errorlevel 1 (
    type "%BUILD%\radar-render-test-build.log"
    echo [build] radar render test build failed.
    popd
    exit /b 1
)
set "PATH=%STEAMAUDIO%\lib\windows-x64;%PATH%"
"%BUILD%\radar_render_test.exe" "%REPO%\scripts\Mods\OP1Access\Scripts\main.lua" "%REPO%\scripts\Mods\OP1Access\Assets" >"%BUILD%\radar-render-test.log" 2>&1
if errorlevel 1 (
    type "%BUILD%\radar-render-test.log"
    echo [build] The radar render test failed.
    popd
    exit /b 1
)
echo [build] Radar render test passed.
popd
"%BUILD%\luac.exe" -p "%REPO%\scripts\Mods\OP1Access\Scripts\main.lua"
if errorlevel 1 (
    echo [build] main.lua does not compile.
    exit /b 1
)
echo [build] main.lua compiles.
set LUATEST_DIR=%TEMP%\op1access-luatest-%RANDOM%%RANDOM%
mkdir "%LUATEST_DIR%"
:: every unit test in tests\lua; each one gets main.lua and a scratch folder
set LUATEST_FAILED=0
if exist "%BUILD%\luatest.log" del "%BUILD%\luatest.log"
for %%T in ("%REPO%\tests\lua\*_test.lua") do (
    echo == %%~nxT>>"%BUILD%\luatest.log"
    "%BUILD%\lua.exe" "%%~fT" "%REPO%\scripts\Mods\OP1Access\Scripts\main.lua" "%LUATEST_DIR%" >>"%BUILD%\luatest.log" 2>&1
    if errorlevel 1 set LUATEST_FAILED=1
)
rmdir /s /q "%LUATEST_DIR%"
if not "%LUATEST_FAILED%"=="0" (
    type "%BUILD%\luatest.log"
    echo [build] The Lua unit tests failed.
    exit /b 1
)
echo [build] Lua unit tests passed.
if defined NO_DEPLOY (
    echo [build] Done ^(--no-deploy^).
    exit /b 0
)

:: ---------------------------------------------------------------------
:: Step 3: Deploy
:: ---------------------------------------------------------------------
copy /Y "%SHIM_OUT%" "%GAME_MODS%\Scripts\OP1AccessShim.dll" >nul || (
    echo [build] Copy SHIM failed.
    exit /b 1
)
copy /Y "%STEAMAUDIO%\lib\windows-x64\phonon.dll" "%GAME_BIN%\phonon.dll" >nul || (
    echo [build] Copy phonon.dll failed.
    exit /b 1
)
:: Speech used to go through Tolk.dll and its bridge DLLs; Prism is linked in now.
for %%D in (Tolk.dll nvdaControllerClient64.dll SAAPI64.dll) do (
    if exist "%GAME_MODS%\Scripts\%%D" del /Q "%GAME_MODS%\Scripts\%%D"
)
:: Prism is MPL-2.0 and bundles third-party code: ship its notices with the mod.
if not exist "%GAME_MODS%\licenses\prism" mkdir "%GAME_MODS%\licenses\prism"
copy /Y "%PRISM_SRC%\LICENSE" "%GAME_MODS%\licenses\prism\LICENSE" >nul
copy /Y "%PRISM_SRC%\NOTICE" "%GAME_MODS%\licenses\prism\NOTICE" >nul
xcopy /E /I /Y /Q "%PRISM_SRC%\LICENSES" "%GAME_MODS%\licenses\prism\LICENSES" >nul
:: Assets folder for custom cue sounds: ensure it exists + ship the README (never clobber user files)
if not exist "%GAME_MODS%\Assets" mkdir "%GAME_MODS%\Assets"
if exist "%REPO%\scripts\Mods\OP1Access\Assets\README.md" copy /Y "%REPO%\scripts\Mods\OP1Access\Assets\README.md" "%GAME_MODS%\Assets\README.md" >nul
:: ...and the shipped sounds it doesn't have yet (a new one such as chest.flac); one already
:: there may be the user's own, so it is never overwritten
for %%F in ("%REPO%\scripts\Mods\OP1Access\Assets\*.flac" "%REPO%\scripts\Mods\OP1Access\Assets\*.mp3" "%REPO%\scripts\Mods\OP1Access\Assets\*.wav") do (
    if not exist "%GAME_MODS%\Assets\%%~nxF" copy /Y "%%~F" "%GAME_MODS%\Assets\%%~nxF" >nul
)
echo [build] Deployed to: "%GAME_MODS%\Scripts"
echo [build] Done.

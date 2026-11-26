@echo off
setlocal EnableExtensions EnableDelayedExpansion
title YT-DLP Smart Downloader
cd /d "%~dp0"

set "OUT=%~dp0Downloads"
set "STAGE=%TEMP%\YTDP_STAGE_%RANDOM%%RANDOM%"
mkdir "%OUT%" >nul 2>&1
mkdir "%STAGE%" >nul 2>&1

cls
echo =================================================
echo             SMART YT-DLP DOWNLOADER
echo =================================================
echo.

where yt-dlp >nul 2>&1 || (
 echo ERROR: yt-dlp not found in PATH.
 echo Install: winget install yt-dlp.yt-dlp
 pause
 exit /b 1
)
where ffmpeg >nul 2>&1 || (
 echo ERROR: FFmpeg not found in PATH.
 echo Install: winget install Gyan.FFmpeg
 pause
 exit /b 1
)
where ffprobe >nul 2>&1 || (
 echo ERROR: FFprobe not found in PATH.
 pause
 exit /b 1
)
echo [OK] yt-dlp, FFmpeg and FFprobe found.
echo.

choice /c YN /m "Update yt-dlp now"
if errorlevel 2 goto URL
yt-dlp -U
echo.

:URL
set "URL="
set /p "URL=Paste video URL: "
if not defined URL goto URL

echo.
echo [INFO] Inspecting formats (details hidden)...
yt-dlp --no-playlist -F "%URL%" > "%STAGE%\formats.txt" 2> "%STAGE%\inspect_error.txt"
if errorlevel 1 (
 echo Could not inspect this URL. It may be private, unavailable, or unsupported.
 type "%STAGE%\inspect_error.txt"
 goto CLEANEXIT
)

:: Create concise resolution list from yt-dlp format table. Only heights from video formats.
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -Raw '%STAGE%\formats.txt'; $h=[regex]::Matches($t,'(?m)^\s*\S+\s+\S+\s+\d+x(\d+)\s+') | ForEach-Object {[int]$_.Groups[1].Value}; $h | Sort-Object -Unique -Descending | Set-Content -LiteralPath '%STAGE%\heights.txt'"
if not exist "%STAGE%\heights.txt" (
 echo Could not detect resolutions. Continuing with best available only.
)

echo.
echo ================= AVAILABLE QUALITY ================
echo 0. Best available
set "N=0"
if exist "%STAGE%\heights.txt" (
 for /f "usebackq delims=" %%H in ("%STAGE%\heights.txt") do (
  set /a N+=1
  set "H!N!=%%H"
  echo !N!. %%Hp
 )
)
echo ==================================================
set "Q="
set /p "Q=Select quality: "
set "HEIGHT="
if "%Q%"=="0" goto TYPE
set "N=0"
if exist "%STAGE%\heights.txt" (
 for /f "usebackq delims=" %%H in ("%STAGE%\heights.txt") do (
  set /a N+=1
  if "!N!"=="%Q%" set "HEIGHT=%%H"
 )
)
if not defined HEIGHT (
 echo Invalid choice. Please select from the list.
 goto URL
)

:TYPE
echo.
echo Download type:
echo 1. Video with audio
echo 2. Video without audio
echo 3. Audio only
set "TYPE="
set /p "TYPE=Choose 1-3: "
if "%TYPE%"=="3" goto AUDIO
if "%TYPE%"=="1" goto COMPAT
if "%TYPE%"=="2" goto COMPAT
goto TYPE

:COMPAT
echo.
echo Compatibility preference:
echo 1. PC - MKV container (avoid re-encoding)
echo 2. Mobile - MP4/H.264 preference
echo 3. PC + Mobile - MP4/H.264 preference
set "COMP="
set /p "COMP=Choose 1-3: "
if "%COMP%"=="1" goto BUILD
if "%COMP%"=="2" goto BUILD
if "%COMP%"=="3" goto BUILD
goto COMPAT

:BUILD
set "FORMAT="
if "%TYPE%"=="2" (
 if defined HEIGHT (set "FORMAT=bv*[height<=!HEIGHT!]/bv*") else (set "FORMAT=bv*")
) else (
 if defined HEIGHT (set "FORMAT=bv*[height<=!HEIGHT!]+ba/b[height<=!HEIGHT!]/bv*+ba/b") else (set "FORMAT=bv*+ba/b")
)
if "%COMP%"=="2" set "FORMAT=bv*[vcodec^=avc1]+ba/b[ext=mp4]/bv*+ba/b"
if "%COMP%"=="3" set "FORMAT=bv*[vcodec^=avc1]+ba/b[ext=mp4]/bv*+ba/b"
if defined HEIGHT if not "%COMP%"=="1" set "FORMAT=bv*[height<=!HEIGHT!][vcodec^=avc1]+ba/bv*[height<=!HEIGHT!]+ba/b"
if "%COMP%"=="1" set "MERGE=mkv" else set "MERGE=mp4"
goto ESTIMATE

:AUDIO
echo.
echo Audio format:
echo 1. MP3
echo 2. M4A
echo 3. Best/original
set "AF="
set /p "AF=Choose 1-3: "
if "%AF%"=="1" set "AFMT=mp3"
if "%AF%"=="2" set "AFMT=m4a"
if "%AF%"=="3" set "AFMT=original"
if not defined AFMT goto AUDIO
set "TYPE=3"
goto ESTIMATE

:ESTIMATE
set "SIZE=Unknown"
if "%TYPE%"=="3" (
 set "SIZE=Audio size may be approximate"
) else (
 yt-dlp --no-playlist --simulate --print "filesize_approx" -f "%FORMAT%" "%URL%" > "%STAGE%\size.txt" 2>nul
 powershell -NoProfile -Command ^
 "$v=Get-Content '%STAGE%\size.txt' -ErrorAction SilentlyContinue | Where-Object {$_ -match '^\d+$'} | ForEach-Object {[double]$_};" ^
 "if($v){$s=($v|Measure-Object -Sum).Sum; if($s -ge 1GB){'{0:N2} GB' -f ($s/1GB)}elseif($s -ge 1MB){'{0:N1} MB' -f ($s/1MB)}elseif($s -ge 1KB){'{0:N1} KB' -f ($s/1KB)}else{'{0:N0} bytes'}}else{'Unknown'}" > "%STAGE%\sizehuman.txt"
 if exist "%STAGE%\sizehuman.txt" for /f "usebackq delims=" %%S in ("%STAGE%\sizehuman.txt") do set "SIZE=%%S"
)
echo.
echo ================= DOWNLOAD SUMMARY ================
echo URL: %URL%
if defined HEIGHT (echo Requested resolution: %HEIGHT%p) else (echo Requested resolution: Best available)
if "%TYPE%"=="3" (echo Type: Audio only - %AFMT%) else (echo Type: Video type %TYPE%)
if not "%TYPE%"=="3" echo Compatibility: %COMP%
echo Estimated size: !SIZE!
echo Output folder: %OUT%
echo Filename: Video title [actual-resolution].ext
echo.
choice /c YN /m "Start download"
if errorlevel 2 goto CLEANEXIT

if "%TYPE%"=="3" goto AUDIOGO
if "%COMP%"=="1" (
 yt-dlp --no-playlist -f "%FORMAT%" --merge-output-format mkv -o "%STAGE%\%%(title)s.%%(ext)s" "%URL%"
) else (
 yt-dlp --no-playlist -f "%FORMAT%" --merge-output-format mp4 -o "%STAGE%\%%(title)s.%%(ext)s" "%URL%"
)
goto TAGFILES

:AUDIOGO
if "%AFMT%"=="mp3" yt-dlp --no-playlist -x --audio-format mp3 --audio-quality 0 -o "%STAGE%\%%(title)s.%%(ext)s" "%URL%"
if "%AFMT%"=="m4a" yt-dlp --no-playlist -x --audio-format m4a -o "%STAGE%\%%(title)s.%%(ext)s" "%URL%"
if "%AFMT%"=="original" yt-dlp --no-playlist -x -o "%STAGE%\%%(title)s.%%(ext)s" "%URL%"
goto TAGFILES

:TAGFILES
 echo.
 echo [INFO] Applying resolution tags and moving output...
 powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$out='%OUT%'; $stage='%STAGE%'; Get-ChildItem -LiteralPath $stage -File | Where-Object { $_.Extension -notin '.txt' } | ForEach-Object { $f=$_; $tag=''; $h=& ffprobe -v error -select_streams v:0 -show_entries stream=height -of csv=p=0 $f.FullName 2>$null; if($h -match '^\d+$') { $n=[int]$h; if($n -ge 2000){$tag='2160p'} elseif($n -ge 1300){$tag='1440p'} elseif($n -ge 1000){$tag='1080p'} elseif($n -ge 700){$tag='720p'} elseif($n -ge 460){$tag='480p'} elseif($n -ge 340){$tag='360p'} elseif($n -ge 220){$tag='240p'} else {$tag=($n.ToString()+'p')} }; if($tag -and $f.BaseName -notmatch '\[\d+p\]$') { $new=$f.BaseName+' ['+$tag+']'+$f.Extension } else { $new=$f.Name }; $dest=Join-Path $out $new; if(Test-Path $dest) { $i=1; do { $dest=Join-Path $out ($f.BaseName+' ('+$i+')'+$f.Extension); $i++ } while(Test-Path $dest) }; Move-Item -LiteralPath $f.FullName -Destination $dest; Write-Host ('SAVED: '+(Split-Path $dest -Leaf)) }"
 goto CLEANEXIT

:CLEANEXIT
if exist "%STAGE%" rmdir /s /q "%STAGE%" >nul 2>&1
echo.
echo Done.
pause
exit /b

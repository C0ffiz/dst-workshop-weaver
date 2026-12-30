@echo off
rem Workshop Weaver: liga e desliga o que fica fora da pasta do mod.
rem
rem   install-uninstall.bat              menu
rem   install-uninstall.bat install      registra o MCP nas ferramentas de IA
rem   install-uninstall.bat uninstall    desfaz so o que o install fez
rem   install-uninstall.bat check        mostra a situacao, sem mudar nada
rem
rem O mod funciona no jogo sem rodar isto, menos a busca no Workshop. Aqui so ficam as verificacoes que
rem precisam existir antes do Node; o resto esta em workspace\setup.mjs.
rem Sem blocos entre parenteses: o caminho do Steam tem "(x86)".

setlocal DisableDelayedExpansion
chcp 65001 >nul
set "WW=%~dp0"
set "COD=1"

if not exist "%WW%modinfo.lua" goto sem_mod
if /i "%~1"=="uninstall" goto acha_node
for %%I in ("%WW%..") do set "PAI=%%~nxI"
for %%I in ("%WW%..\..") do set "AVO=%%~nxI"
if /i "%PAI%"=="mods" goto acha_node
if /i "%AVO%"=="mods" goto pasta_dupla
goto fora_do_lugar

:acha_node
set "NODE=%WW%workspace\bin\node.exe"
if exist "%NODE%" goto roda
set "NODE=node"
where node >nul 2>nul
if errorlevel 1 goto sem_node

:roda
"%NODE%" "%WW%workspace\setup.mjs" %*
set "COD=%ERRORLEVEL%"
goto fim

:sem_mod
echo.
echo  Nao achei modinfo.lua ao lado deste arquivo.
echo  Extraia a pasta inteira do mod antes de rodar.
echo.
echo  modinfo.lua is not next to this file. Extract the whole mod folder first.
goto fim

:pasta_dupla
echo.
echo  A pasta do mod ficou dentro de outra pasta:
echo    "%WW%"
echo  Mova a pasta de dentro para Don't Starve Together\mods e apague a de fora.
echo.
echo  The mod folder is inside another folder. Move the inner one straight into
echo  Don't Starve Together\mods and delete the outer one.
goto fim

:fora_do_lugar
echo.
echo  A pasta do mod esta fora do lugar:
echo    "%WW%"
echo  Ela precisa ficar em Steam\steamapps\common\Don't Starve Together\mods
echo.
echo  Wrong place. The mod folder must be inside the folder above.
goto fim

:sem_node
echo.
echo  O mod ja funciona no jogo. Para buscar no Workshop por dentro dele, editar
echo  mods e usar IAs, instale o Node.js (https://nodejs.org) e rode de novo.
echo.
echo  The mod already works in the game. For the in-game Workshop search, mod
echo  versions and AI tools, install Node.js (https://nodejs.org) and run again.
goto fim

:fim
echo.
if "%~1"=="" pause
exit /b %COD%

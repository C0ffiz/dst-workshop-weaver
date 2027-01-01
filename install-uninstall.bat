@echo off
rem Workshop Weaver, o companheiro: abre, e liga e desliga o que fica fora desta pasta.
rem
rem   install-uninstall.bat              menu
rem   install-uninstall.bat install      registra o MCP nas ferramentas de IA
rem   install-uninstall.bat uninstall    desfaz so o que o install fez
rem   install-uninstall.bat check        mostra a situacao, sem mudar nada
rem
rem Quem instala o companheiro e o install.ps1. Aqui so fica a procura do Node; o resto esta em workspace\setup.mjs.
rem Sem blocos entre parenteses: o caminho do Steam tem "(x86)".

setlocal DisableDelayedExpansion
chcp 65001 >nul
set "WW=%~dp0"
set "COD=1"

if not exist "%WW%workspace\setup.mjs" goto sem_pasta
set "NODE=%WW%workspace\bin\node.exe"
if exist "%NODE%" goto roda
set "NODE=node"
where node >nul 2>nul
if errorlevel 1 goto sem_node

:roda
"%NODE%" "%WW%workspace\setup.mjs" %*
set "COD=%ERRORLEVEL%"
goto fim

:sem_pasta
echo.
echo  Falta a pasta workspace ao lado deste arquivo. Extraia a pasta inteira antes de rodar.
echo.
echo  The workspace folder is missing next to this file. Extract the whole folder first.
goto fim

:sem_node
echo.
echo  Falta o Node.js 18 ou mais novo. O install.ps1 cuida disso:
echo  Node.js 18 or newer is missing. install.ps1 takes care of it:
echo.
echo    https://github.com/C0ffiz/dst-workshop-weaver#companion
goto fim

:fim
echo.
if "%~1"=="" pause
exit /b %COD%

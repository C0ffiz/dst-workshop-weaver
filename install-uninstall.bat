@echo off
setlocal EnableDelayedExpansion
rem ================================================================
rem  Workshop Weaver - instalador / desinstalador do ambiente externo
rem
rem  Uso:
rem    install-uninstall.bat            (menu interativo)
rem    install-uninstall.bat install     configura o ambiente externo
rem    install-uninstall.bat uninstall  reverte tudo que o install criou
rem    install-uninstall.bat check      so valida e informa (nao muda nada)
rem
rem  O MOD NAO PRECISA disto para funcionar: sem executar este arquivo o jogo
rem  continua carregando o Weaver normalmente. Isto aqui e so para o
rem  companheiro (workspace/) e para registrar o MCP nas ferramentas de IA.
rem ================================================================

set "WWDIR=%~dp0"
if "%WWDIR:~-1%"=="\" set "WWDIR=%WWDIR:~0,-1%"
set "STATE=%WWDIR%\state"
set "MANIFEST=%STATE%\installed-manifest.txt"
set "INSTALLLOG=%STATE%\install.log"
set "MODNAME=dst-workshop-weaver"

rem ---------------------------------------------------------------- checks de local

if exist "%WWDIR%\modinfo.lua" (
    set "LOC_OK=1"
) else (
    set "LOC_OK=0"
    set "LOC_MSG=modinfo.lua nao encontrado em %WWDIR% - esta e a pasta certa do mod?"
)
if "%LOC_OK%"=="1" (
    for %%I in ("%WWDIR%\..") do set "PARENTDIR=%%~nxI"
    if /I not "!PARENTDIR!"=="mods" (
        set "LOC_OK=0"
        set "LOC_MSG=A pasta pai se chama '!PARENTDIR!' e nao 'mods'."
        if exist "%WWDIR%\%MODNAME%\modinfo.lua" (
            set "LOC_MSG=!LOC_MSG! Voce extraiu um nivel a mais: existe %MODNAME%\%MODNAME%. Mova o conteudo de %MODNAME% para cima."
        ) else (
            set "LOC_MSG=!LOC_MSG! A pasta do mod precisa estar em ...\Steam\steamapps\common\Don't Starve Together\mods\"
        )
    )
)

rem ---------------------------------------------------------------- ferramentas

set "HAS_NODE=0"
where node >nul 2>nul && set "HAS_NODE=1"
set "HAS_CLAUDE=0"
where claude >nul 2>nul && set "HAS_CLAUDE=1"
set "COMPANION="
if exist "%WWDIR%\workspace\bin\ww.exe" set "COMPANION=%WWDIR%\workspace\bin\ww.exe"
set "CODEXCFG=%USERPROFILE%\.codex\config.toml"
set "CODEXAGENTS=%USERPROFILE%\.codex\AGENTS.md"
set "CLAUDEGLOBAL=%USERPROFILE%\.claude\CLAUDE.md"
set "WINDSURFGLOBAL=%USERPROFILE%\.windsurf\memories\global_rules.md"

rem ---------------------------------------------------------------- entrada

set "MODE=%~1"
if "%MODE%"=="" goto menu
if /I "%MODE%"=="install" goto do_install
if /I "%MODE%"=="uninstall" goto do_uninstall
if /I "%MODE%"=="check" goto do_check
echo Modo desconhecido: %MODE%
echo Uso: %~nx0 [install^|uninstall^|check]
exit /b 2

:menu
echo ================================================================
echo  Workshop Weaver - setup do ambiente externo
echo ================================================================
echo  A pasta do mod: %WWDIR%
if "%LOC_OK%"=="1" (echo  Local: OK) else (echo  Local: PROBLEMA)
if not "%LOC_OK%"=="1" echo   !LOC_MSG!
echo.
echo   [1] Instalar    - companheiro + registrar MCP nas ferramentas de IA
echo   [2] Desinstalar - reverter o que o install criou ^(state\ fica intacto^)
echo   [3] Apenas verificar
echo   [4] Sair
choice /C 1234 /N /M "Escolha: "
set "CHOICE=%ERRORLEVEL%"
if "%CHOICE%"=="1" goto do_install
if "%CHOICE%"=="2" goto do_uninstall
if "%CHOICE%"=="3" goto do_check
exit /b 0

:do_check
call :report
echo.
echo Nada foi modificado ^(modo verificar^).
if "%CHOICE%"=="" pause
exit /b 0

rem ================================================================
rem  INSTALL
rem ================================================================
:do_install
call :ensure_state
if not exist "%MANIFEST%" type nul > "%MANIFEST%"

echo.
echo === 1/4 Local ===
if "%LOC_OK%"=="0" (
    echo PROBLEMA DE LOCAL: !LOC_MSG!
    echo Corrija a posicao da pasta antes de instalar. Nada foi alterado.
    if "%CHOICE%"=="" pause
    exit /b 1
)
echo Local OK: %WWDIR%

echo.
echo === 2/4 Companheiro ===
if not "%HAS_NODE%"=="1" goto companion_nobin
echo Node.js encontrado. Para rodar o daemon:
echo   node "%WWDIR%\workspace\ww.mjs" serve
goto companion_done
:companion_nobin
if not "%COMPANION%"=="" echo Node ausente, mas existe binario empacotado: %COMPANION%
if not "%COMPANION%"=="" goto companion_done
echo AVISO: Node.js nao encontrado e sem binario em workspace\bin\.
echo O mod funciona igual; so o companheiro e o MCP ficam indisponiveis.
:companion_done

echo.
echo === 3/4 Registro MCP nas ferramentas de IA ===
set "REGISTER_ALL=1"
if "%CHOICE%"=="" (
    choice /C SN /N /M "Registrar o MCP dst_mod_bridge nas ferramentas detectadas? [S/N] "
    if "!ERRORLEVEL!"=="2" set "REGISTER_ALL=0"
)
if "%REGISTER_ALL%"=="1" (
    if "%HAS_CLAUDE%"=="1" (
        echo [Claude Code] registrando via claude mcp add...
        call :manifest_add "CMD|claude mcp remove dst_mod_bridge -s user"
        claude mcp add dst_mod_bridge -s user -- node "%WWDIR%\workspace\mcp-server.mjs" >>"%INSTALLLOG%" 2>&1 && (echo   ok) || (echo   falhou - veja %INSTALLLOG%)
    ) else (
        echo [Claude Code] CLI nao encontrada - o projeto ja tem .mcp.json, nada a fazer.
    )
    if exist "%CODEXCFG%" (
        findstr /C:">>> dst-workshop-weaver" "%CODEXCFG%" >nul 2>nul && (
            echo [Codex CLI] bloco ja presente em config.toml
        ) || call :codex_append
    ) else echo [Codex CLI] ~/.codex/config.toml nao existe - pulado.
) else echo Registro MCP pulado por escolha do usuario.

echo.
echo === 4/4 Regras globais (opcional) ===
set "SYNC_GLOBAL=1"
if "%CHOICE%"=="" (
    choice /C SN /N /M "Sincronizar regras globais (~/.claude/CLAUDE.md etc.) com backup? [S/N] "
    if "!ERRORLEVEL!"=="2" set "SYNC_GLOBAL=0"
)
if "%SYNC_GLOBAL%"=="1" (
    call :sync_global "%CLAUDEGLOBAL%"
    call :sync_global "%CODEXAGENTS%"
    call :sync_global "%WINDSURFGLOBAL%"
) else echo Regras globais puladas.

echo.
echo === Concluido ===
echo O que foi criado/alterado esta listado em: %MANIFEST%
echo Para reverter tudo: %~nx0 uninstall
echo O mod ja funciona no jogo SEM nada disto; state\ guarda os seus dados.
if "%CHOICE%"=="" pause
exit /b 0

rem ================================================================
rem  UNINSTALL
rem ================================================================
:do_uninstall
echo.
echo === Desinstalando ambiente externo ===
if not exist "%MANIFEST%" (
    echo Nenhum manifesto de instalacao encontrado - nada a reverter.
    goto after_uninstall
)
rem BACKUP|original|copia  → restaura e apaga a copia
for /f "usebackq tokens=1-3 delims=|" %%A in ("%MANIFEST%") do (
    if /I "%%A"=="BACKUP" (
        if exist "%%C" (
            copy /y "%%C" "%%B" >nul && echo   restaurado: %%B
            del "%%C" >nul
        )
    )
    if /I "%%A"=="CREATED" if exist "%%B" (
        del "%%B" && echo   removido: %%B
    )
    if /I "%%A"=="APPENDED" if exist "%%B" call :strip_section "%%B"
)
if "%HAS_CLAUDE%"=="1" (
    claude mcp remove dst_mod_bridge -s user >>"%INSTALLLOG%" 2>&1 && echo [Claude Code] registro removido
)
copy /y "%MANIFEST%" "%INSTALLLOG%.manifest.prev" >nul
del "%MANIFEST%" >nul 2>nul
:after_uninstall
echo.
echo Pronto. O state\ do mod foi PRESERVADO ^(memorias, quadro, relatorios^).
echo Para remover o mod por completo, apague a pasta:
echo   %WWDIR%
if "%CHOICE%"=="" pause
exit /b 0

rem ================================================================
rem  funcoes
rem ================================================================

:ensure_state
if not exist "%STATE%" mkdir "%STATE%"
if not exist "%STATE%\log" mkdir "%STATE%\log"
goto :eof

:codex_append
call :backup_file "%CODEXCFG%"
>>"%CODEXCFG%" echo.
>>"%CODEXCFG%" echo ; >>> dst-workshop-weaver
>>"%CODEXCFG%" echo [mcp_servers.dst_mod_bridge]
>>"%CODEXCFG%" echo command = "node"
>>"%CODEXCFG%" echo args = ['%WWDIR%\workspace\mcp-server.mjs']
>>"%CODEXCFG%" echo ; <<< dst-workshop-weaver
echo [Codex CLI] bloco acrescentado a %CODEXCFG%
goto :eof

:report
echo --- verificar ---
if "%LOC_OK%"=="1" (echo Local: OK) else (echo Local: PROBLEMA - !LOC_MSG!)
if "%LOC_OK%"=="1" echo Pasta: %WWDIR%
if "%HAS_NODE%"=="1" (echo Node.js: OK) else echo Node.js: ausente
if not "%COMPANION%"=="" echo Binario do companheiro: %COMPANION%
if "%HAS_CLAUDE%"=="1" (echo Claude Code CLI: OK) else echo Claude Code CLI: ausente
if exist "%CODEXCFG%" echo Codex config.toml: presente
if exist "%CLAUDEGLOBAL%" echo Regra global Claude: presente
if exist "%CODEXAGENTS%" echo Regra global Codex: presente
if exist "%WINDSURFGLOBAL%" echo Regra global Windsurf: presente
if exist "%MANIFEST%" echo Manifesto de instalacao: presente
goto :eof

:manifest_add
echo %~1>>"%MANIFEST%"
goto :eof

:backup_file
if not exist "%~1" goto :eof
set "BK=%~1.wwbak-%RANDOM%"
copy /y "%~1" "!BK!" >nul && (
    call :manifest_add "BACKUP|%~1|!BK!"
    echo   backup: !BK!
)
goto :eof

:sync_global
if not exist "%~1" (
    call :manifest_add "CREATED|%~1"
    call :write_global_block >"%~1"
    echo   criado: %~1
    goto :eof
)
findstr /C:"dst-workshop-weaver:start" "%~1" >nul 2>nul && (
    echo   %~1 ja tem a secao do Weaver
    goto :eof
)
call :backup_file "%~1"
call :write_global_block >>"%~1"
call :manifest_add "APPENDED|%~1"
echo   secao acrescentada: %~1
goto :eof

:write_global_block
echo.
echo <!-- dst-workshop-weaver:start -->
echo # Workshop Weaver ^(regra global^)
echo Se o projeto "dst-workshop-weaver" existir no seu computador, leia o
echo arquivo `ai/START-HERE.md` dentro dele antes de trabalhar em mods
echo e siga as regras de `ai/RULES.md` ^(memoria so-crescente, quadro de
echo tarefas, agente identificado^).
echo <!-- dst-workshop-weaver:end -->
goto :eof

:strip_section
set "INFILE=%~1"
set "TMPF=%INFILE%.wwstrip"
powershell -NoProfile -Command "$l = Get-Content -LiteralPath '%INFILE%'; $o = @(); $skip = $false; foreach ($x in $l) { if ($x -match 'dst-workshop-weaver:start') { $skip = $true; continue }; if ($x -match 'dst-workshop-weaver:end') { $skip = $false; continue }; if (-not $skip) { $o += $x } }; Set-Content -LiteralPath '%TMPF%' -Value $o"
if exist "%TMPF%" (
    copy /y "%TMPF%" "%INFILE%" >nul
    del "%TMPF%" >nul
    echo   secao removida de: %INFILE%
)
goto :eof

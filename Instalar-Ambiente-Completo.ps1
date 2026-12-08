$ErrorActionPreference = "Stop"
$ProjectDir = $PSScriptRoot
$StateFile  = Join-Path $ProjectDir ".install-state.json"

function Get-RecommendedWslBaseDir {
    $drives = @(Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Free -gt 0 -and $_.Root -match "^[A-Z]:\\$" })
    $nonSys = $drives | Where-Object { $_.Name -ne ($env:SystemDrive.TrimEnd(':')) -and ($_.Free / 1GB) -ge 35 } | Sort-Object Free -Descending | Select-Object -First 1
    if ($nonSys) {
        return "$($nonSys.Name):\WSL"
    }
    return "$($env:SystemDrive)\WSL"
}

Write-Host "==================================================================" -ForegroundColor Cyan
Write-Host " INSTALADOR UNIFICADO: WSL2 + Ubuntu 26.04 Desktop + Firebird 5.0" -ForegroundColor Cyan
Write-Host "==================================================================" -ForegroundColor Cyan

$ver = [Environment]::OSVersion.Version
$ubr = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue).UBR
if ($ver.Build -lt 19041 -or ($ver.Build -lt 22000 -and $ubr -lt 2311)) {
    Write-Host "`nERRO: Este instalador requer Windows 10 22H2 atualizado (Build 19045.2311+) ou Windows 11." -ForegroundColor Red
    Read-Host "Pressione Enter para sair"
    exit 1
}

if (Test-Path $StateFile) {
    $state = Get-Content $StateFile -Raw | ConvertFrom-Json
    Write-Host "`nRetomando configuracao salva:" -ForegroundColor Yellow
    Write-Host " - Pasta base do WSL2 : $($state.BaseDir)"
    Write-Host " - Instalar Firebird 5: $($state.InstallFirebird)"
    Write-Host " - Instalar Lazarus 5 : $($state.InstallLazarus)"
}
else {
    Write-Host "`nDiscos detectados neste computador:" -ForegroundColor Green
    Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Free -gt 0 -and $_.Root -match "^[A-Z]:\\$" } |
        Select-Object Name, @{N="Livre_GB";E={[math]::Round($_.Free/1GB,1)}}, @{N="Usado_GB";E={[math]::Round($_.Used/1GB,1)}} |
        Format-Table -AutoSize | Out-Host

    $recDir = Get-RecommendedWslBaseDir
    $inDir = Read-Host "Onde deseja armazenar a VM e instaladores do WSL2? (Enter para '$recDir')"
    $baseDir = if ([string]::IsNullOrWhiteSpace($inDir)) { $recDir } else { $inDir.Trim() }

    Write-Host "`nEscolha o perfil de instalacao:" -ForegroundColor Cyan
    Write-Host " [1] Completo: Ubuntu 26.04.1 LTS Desktop + Firebird 5.0 (64-bit) + Lazarus 5.0RC1 (Padrao)"
    Write-Host " [2] Banco de Dados: Ubuntu 26.04.1 LTS Desktop + Firebird 5.0 (64-bit)"
    Write-Host " [3] Apenas Sistema: Ubuntu 26.04.1 LTS Desktop (XFCE4 + XRDP + WSLg)"
    $choice = Read-Host "Opcao (Enter para 1)"

    $installFb  = $true
    $installLaz = $true
    if ($choice -eq "2") { $installLaz = $false }
    elseif ($choice -eq "3") { $installFb = $false; $installLaz = $false }

    $state = [PSCustomObject]@{
        BaseDir         = $baseDir
        InstallFirebird = $installFb
        InstallLazarus  = $installLaz
    }
    $state | ConvertTo-Json | Set-Content -Path $StateFile -Encoding ASCII
}

# Verifica se o Hypervisor e o recurso opcional do WSL2 ja estao ativos
$hv = (Get-CimInstance Win32_ComputerSystem).HypervisorPresent
$wslReady = $false
if ($hv) {
    $prevErr = $ErrorActionPreference
    $prevEnc = [Console]::OutputEncoding
    try {
        $ErrorActionPreference = "Continue"
        [Console]::OutputEncoding = [System.Text.Encoding]::Unicode
        $stOut = (wsl.exe --status 2>&1 | Out-String) -replace "`0", ""
        if ($LASTEXITCODE -eq 0 -and $stOut -notmatch "WSL_E_WSL_OPTIONAL_COMPONENT_REQUIRED") {
            $wslReady = $true
        }
    }
    finally {
        [Console]::OutputEncoding = $prevEnc
        $ErrorActionPreference = $prevErr
    }
}

if (-not $wslReady) {
    Write-Host "`n[ETAPA 1/2] O WSL2 ainda nao esta habilitado neste Windows." -ForegroundColor Yellow
    Write-Host "Vamos ativar os recursos do WSL2 (requer permissao de Administrador e 1 reinicializacao)." -ForegroundColor Yellow

    # Agenda a retomada automatica no proximo login do Windows
    $thisScript = Join-Path $ProjectDir "Instalar-Ambiente-Completo.ps1"
    Set-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Name "InstalarUbuntuFirebirdWSL2" -Value "`"$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe`" -NoProfile -ExecutionPolicy Bypass -File `"$thisScript`""

    $step1 = Join-Path $ProjectDir "1-Ativar-WSL2-Admin.ps1"
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $step1 -BaseDir $state.BaseDir
    exit $LASTEXITCODE
}

Write-Host "`n[ETAPA 2/2] WSL2 ativo! Iniciando instalacao e configuracao do Ubuntu Desktop..." -ForegroundColor Green
$step2 = Join-Path $ProjectDir "2-Instalar-Ubuntu-Desktop.ps1"
$step2Args = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $step2, "-BaseDir", $state.BaseDir)
if (-not $state.InstallFirebird) { $step2Args += "-SkipFirebird" }
if (-not $state.InstallLazarus)  { $step2Args += "-SkipLazarus" }

& powershell.exe @step2Args
if ($LASTEXITCODE -eq 0) {
    Remove-Item -Force $StateFile -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Name "InstalarUbuntuFirebirdWSL2" -ErrorAction SilentlyContinue
}

param(
    [string]$BaseDir = "",
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($BaseDir)) {
    $dDrive = Get-PSDrive -Name "D" -PSProvider FileSystem -ErrorAction SilentlyContinue
    $BaseDir = if ($dDrive -and ($dDrive.Free / 1GB) -ge 35) { "D:\WSL" } else { "$env:SystemDrive\WSL" }
}

$LogDir     = Join-Path $BaseDir "Installers"
$StatusFile = Join-Path $LogDir "phase1-status.json"
$LogFile    = Join-Path $LogDir "phase1-install.log"
$MsiLog     = Join-Path $LogDir "wsl-msi.log"

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null

$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "Solicitando permissao de Administrador (UAC)..." -ForegroundColor Yellow
    $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -BaseDir `"$BaseDir`""
    if ($NoPause) { $argList += " -NoPause" }
    $proc = Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argList -Wait -PassThru
    exit $proc.ExitCode
}

Start-Transcript -Path $LogFile -Force | Out-Null

try {
    Write-Host "==========================================================" -ForegroundColor Cyan
    Write-Host " ETAPA 1: Ativando WSL2 e Plataforma de Maquina Virtual" -ForegroundColor Cyan
    Write-Host "==========================================================" -ForegroundColor Cyan

    Write-Host "`n[1/3] Habilitando Subsistema do Windows para Linux..." -ForegroundColor Green
    $p1 = Start-Process -FilePath "dism.exe" -ArgumentList "/online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart" -Wait -PassThru -NoNewWindow
    if ($p1.ExitCode -notin @(0, 3010)) {
        throw "Falha ao habilitar Microsoft-Windows-Subsystem-Linux (Codigo $($p1.ExitCode))"
    }

    Write-Host "`n[2/3] Habilitando Plataforma de Maquina Virtual (WSL2)..." -ForegroundColor Green
    $p2 = Start-Process -FilePath "dism.exe" -ArgumentList "/online /enable-feature /featurename:VirtualMachinePlatform /all /norestart" -Wait -PassThru -NoNewWindow
    if ($p2.ExitCode -notin @(0, 3010)) {
        throw "Falha ao habilitar VirtualMachinePlatform (Codigo $($p2.ExitCode))"
    }

    Write-Host "`n[3/3] Verificando pacote moderno do WSL + WSLg..." -ForegroundColor Green
    $wslExeProg = Join-Path $env:ProgramFiles "WSL\wsl.exe"
    if (Test-Path $wslExeProg) {
        Write-Host "Pacote moderno do WSL + WSLg ja esta instalado!" -ForegroundColor Cyan
        $msiCode = 0
    }
    else {
        $existingMsi = Get-ChildItem -Path $LogDir -Filter "wsl.*.x64.msi" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($existingMsi) {
            $MsiPath = $existingMsi.FullName
        }
        else {
            Write-Host "Baixando pacote MSI oficial mais recente do Microsoft WSL (GitHub)..." -ForegroundColor Yellow
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/microsoft/WSL/releases/latest" -Headers @{ "User-Agent" = "WSL-Installer" }
            $asset = $rel.assets | Where-Object { $_.name -match "^wsl\..*\.x64\.msi$" } | Select-Object -First 1
            if (-not $asset) { throw "Nao foi possivel localizar o pacote MSI x64 no GitHub microsoft/WSL." }
            $MsiPath = Join-Path $LogDir $asset.name
            curl.exe -L --fail --retry 3 -o $MsiPath $asset.browser_download_url
            if ($LASTEXITCODE -ne 0) { throw "Falha no download do MSI do WSL." }
        }

        Write-Host "Instalando $MsiPath..." -ForegroundColor Green
        $p3 = Start-Process -FilePath "msiexec.exe" -ArgumentList "/i `"$MsiPath`" /passive /norestart /L*v `"$MsiLog`"" -Wait -PassThru
        $msiCode = $p3.ExitCode
        if ($msiCode -notin @(0, 3010, 1641)) {
            throw "Falha ao instalar pacote MSI do WSL (Codigo $msiCode)"
        }
    }

    $status = @{
        ok = $true
        dismWsl = $p1.ExitCode
        dismVmp = $p2.ExitCode
        msiCode = $msiCode
        rebootRequired = $true
        timestamp = (Get-Date).ToString("o")
    }
    $status | ConvertTo-Json | Set-Content -Path $StatusFile -Encoding ASCII

    Write-Host "`n==========================================================" -ForegroundColor Green
    Write-Host " SUCESSO! Recursos do WSL2 instalados com exito." -ForegroundColor Green
    Write-Host " Reinicie o Windows; ao voltar, a Etapa 2 abrira sozinha!" -ForegroundColor Yellow
    Write-Host "==========================================================" -ForegroundColor Green

    Stop-Transcript | Out-Null

    if (-not $NoPause) {
        $ans = Read-Host "`nDeseja reiniciar o PC agora? (S/N)"
        if ($ans -match "^[sSyY]") {
            Restart-Computer -Force
        }
    }
    exit 0
}
catch {
    $errStatus = @{
        ok = $false
        error = $_.Exception.Message
        timestamp = (Get-Date).ToString("o")
    }
    $errStatus | ConvertTo-Json | Set-Content -Path $StatusFile -Encoding ASCII
    Write-Host "`nERRO: $($_.Exception.Message)" -ForegroundColor Red
    Stop-Transcript | Out-Null
    if (-not $NoPause) {
        Read-Host "Pressione Enter para sair"
    }
    exit 1
}

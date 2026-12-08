param(
    [string]$BaseDir = "",
    [string]$DefaultUser = "",
    [switch]$SkipFirebird,
    [switch]$SkipLazarus
)

$ErrorActionPreference = "Stop"
$ProjectDir = $PSScriptRoot
$DistroName = "Ubuntu-26.04"

if ([string]::IsNullOrWhiteSpace($BaseDir)) {
    $dDrive = Get-PSDrive -Name "D" -PSProvider FileSystem -ErrorAction SilentlyContinue
    $BaseDir = if ($dDrive -and ($dDrive.Free / 1GB) -ge 35) { "D:\WSL" } else { "$env:SystemDrive\WSL" }
}

$InstallersDir   = Join-Path $BaseDir "Installers"
$InstallLocation = Join-Path $BaseDir "Ubuntu"
$WslImage        = Join-Path $InstallersDir "ubuntu-26.04.1-wsl-amd64.wsl"
$RdpFile         = Join-Path $ProjectDir "Ubuntu-Desktop.rdp"
$LauncherBat     = Join-Path $ProjectDir "Abrir-Ubuntu-Desktop.bat"

function ConvertTo-WslPath([string]$WinPath) {
    $full = [System.IO.Path]::GetFullPath($WinPath)
    $drive = $full.Substring(0, 1).ToLower()
    $rest  = $full.Substring(2).Replace("\", "/")
    return "/mnt/$drive$rest"
}

function Get-WslDistros {
    $prev = [Console]::OutputEncoding
    $prevErr = $ErrorActionPreference
    try {
        $ErrorActionPreference = "Continue"
        [Console]::OutputEncoding = [System.Text.Encoding]::Unicode
        $raw = @(wsl.exe --list --quiet 2>$null)
        return @($raw | ForEach-Object { ($_ -replace "`0", "").Trim() } | Where-Object { $_ -ne "" })
    }
    finally {
        [Console]::OutputEncoding = $prev
        $ErrorActionPreference = $prevErr
    }
}

Write-Host "==================================================================" -ForegroundColor Cyan
Write-Host " ETAPA 2: Instalando Ubuntu 26.04.1 LTS Desktop em $BaseDir" -ForegroundColor Cyan
Write-Host "==================================================================" -ForegroundColor Cyan

$hv = (Get-CimInstance Win32_ComputerSystem).HypervisorPresent
if (-not $hv) {
    Write-Host "`nATENCAO: O Hypervisor do Windows ainda nao esta ativo!" -ForegroundColor Yellow
    Write-Host "Execute primeiro o INSTALAR-TUDO.bat (ou 1-Ativar-WSL2.bat) e reinicie o Windows." -ForegroundColor Yellow
    Read-Host "`nPressione Enter para sair"
    exit 1
}

New-Item -ItemType Directory -Force -Path $InstallersDir, $InstallLocation | Out-Null

# 1. Configura .wslconfig proporcional ao hardware da maquina
$wslConfigPath = Join-Path $env:USERPROFILE ".wslconfig"
$osInfo  = Get-CimInstance Win32_OperatingSystem
$totalGb = [math]::Max(4, [math]::Round($osInfo.TotalVisibleMemorySize / 1MB))
$wslRam  = [math]::Min(16, [math]::Max(4, [int][math]::Floor($totalGb / 2)))
$logical = [Environment]::ProcessorCount
$wslCpus = [math]::Min(12, [math]::Max(2, [int][math]::Floor($logical / 2)))
$swapEsc = (Join-Path $BaseDir "swap.vhdx").Replace("\", "\\")

if ((Test-Path $wslConfigPath) -and -not (Test-Path "$wslConfigPath.bak")) {
    Copy-Item -Force $wslConfigPath "$wslConfigPath.bak"
}
@"
[wsl2]
memory=${wslRam}GB
processors=${wslCpus}
swap=4GB
swapFile=$swapEsc
localhostForwarding=true
guiApplications=true
vmIdleTimeout=-1
"@ | Set-Content -Path $wslConfigPath -Encoding ASCII
Write-Host "`n[1/7] .wslconfig ajustado (${wslRam}GB RAM, ${wslCpus} CPUs, swap em $BaseDir)." -ForegroundColor Green

wsl.exe --set-default-version 2

# 2. Download e importacao do Ubuntu 26.04.1 LTS
$distros = Get-WslDistros
if ($distros -notcontains $DistroName) {
    if (-not (Test-Path $WslImage)) {
        Write-Host "`n[2/7] Baixando imagem oficial do Ubuntu 26.04.1 LTS (~400 MB)..." -ForegroundColor Yellow
        curl.exe -L --fail --retry 3 -o $WslImage "https://releases.ubuntu.com/26.04.1/ubuntu-26.04.1-wsl-amd64.wsl"
        if ($LASTEXITCODE -ne 0) { throw "Falha ao baixar a imagem oficial do Ubuntu 26.04.1 LTS." }
    }
    Write-Host "`n[2/7] Importando Ubuntu 26.04.1 LTS para $InstallLocation..." -ForegroundColor Green
    wsl.exe --install --from-file "$WslImage" --location "$InstallLocation" --name "$DistroName" --no-launch
    $distros = Get-WslDistros
    if ($distros -notcontains $DistroName) {
        wsl.exe --import "$DistroName" "$InstallLocation" "$WslImage" --version 2
    }
}
else {
    Write-Host "`n[2/7] Distribuicao $DistroName ja registrada no WSL2." -ForegroundColor Green
}

wsl.exe --set-default "$DistroName"

# 3. Criacao ou verificacao da conta de usuario Linux
Write-Host "`n[3/7] Verificando conta de usuario no Ubuntu..." -ForegroundColor Green
$existingUser = (wsl.exe -d "$DistroName" -u root -- awk -F: '$3 >= 1000 && $3 < 60000 {print $1; exit}' /etc/passwd 2>$null | Out-String).Trim()

if ([string]::IsNullOrWhiteSpace($existingUser)) {
    $suggestedUser = ($env:USERNAME.ToLower() -replace "[^a-z0-9_-]", "")
    if ([string]::IsNullOrWhiteSpace($suggestedUser)) { $suggestedUser = "ubuntu" }

    if ([string]::IsNullOrWhiteSpace($DefaultUser)) {
        Write-Host "`nEscolha seu usuario e senha para o Linux e para a Area de Trabalho Remota:" -ForegroundColor Cyan
        $inputUser = Read-Host "Nome de usuario Linux (Enter para usar '$suggestedUser')"
        $linuxUser = if ([string]::IsNullOrWhiteSpace($inputUser)) { $suggestedUser } else { ($inputUser.Trim().ToLower() -replace "[^a-z0-9_-]", "") }
        if ([string]::IsNullOrWhiteSpace($linuxUser)) { $linuxUser = $suggestedUser }
    }
    else {
        $linuxUser = $DefaultUser.Trim().ToLower()
    }

    while ($true) {
        $sec1 = Read-Host "Digite uma senha para '$linuxUser'" -AsSecureString
        $sec2 = Read-Host "Confirme a senha" -AsSecureString
        $bstr1 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec1)
        $bstr2 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec2)
        try {
            $plain1 = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr1)
            $plain2 = [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr2)
            if ([string]::IsNullOrEmpty($plain1)) {
                Write-Host "A senha nao pode ser vazia." -ForegroundColor Yellow
                continue
            }
            if ($plain1 -ne $plain2) {
                Write-Host "As senhas nao conferem. Tente novamente." -ForegroundColor Yellow
                continue
            }
            wsl.exe -d "$DistroName" -u root -- useradd -m -s /bin/bash -G sudo "$linuxUser"
            foreach ($grp in @("adm", "cdrom", "dip", "plugdev", "video", "render", "audio")) {
                wsl.exe -d "$DistroName" -u root -- sh -c "getent group $grp >/dev/null && usermod -aG $grp '$linuxUser' || true"
            }
            "$($linuxUser):$($plain1)" | wsl.exe -d "$DistroName" -u root -- chpasswd
            break
        }
        finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr1)
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr2)
        }
    }
    Write-Host "Usuario '$linuxUser' criado com sucesso!" -ForegroundColor Green
}
else {
    $linuxUser = $existingUser
    Write-Host "Usuario '$linuxUser' ja configurado." -ForegroundColor Green
}

$wslProjectDir = ConvertTo-WslPath $ProjectDir
$wslUserProfile = ConvertTo-WslPath $env:USERPROFILE

# 4. Provisionamento do Ubuntu Desktop (XFCE4 + XRDP X11 isolado + PT-BR + Chrome)
Write-Host "`n[4/7] Instalando e configurando Ubuntu Desktop (XFCE4 + XRDP + PT-BR + Chrome)..." -ForegroundColor Green
wsl.exe -d "$DistroName" -u root -- sh -c "tr -d '\r' < '$wslProjectDir/setup-ubuntu-desktop.sh' | bash -s -- '$linuxUser' '$wslUserProfile'"
if ($LASTEXITCODE -ne 0) { throw "Erro na configuracao do Ubuntu Desktop (Codigo $LASTEXITCODE)." }

# Reinicia uma vez para garantir systemd=true ativo antes de servicos como Firebird/XRDP
wsl.exe --shutdown
Start-Sleep -Seconds 2
Start-Process -FilePath "$env:SystemRoot\System32\wsl.exe" -ArgumentList "-d $DistroName -- sleep infinity" -WindowStyle Hidden
Start-Sleep -Seconds 2

# 5. Firebird 5.0 (64-bit)
if (-not $SkipFirebird) {
    Write-Host "`n[5/7] Preparando e instalando Firebird 5.0 (64-bit)..." -ForegroundColor Green
    $fbDir = Join-Path $InstallersDir "Firebird-5.0"
    New-Item -ItemType Directory -Force -Path $fbDir | Out-Null
    $fbTar = Get-ChildItem -Path $fbDir -Filter "Firebird-5.0.*-linux-x64.tar.gz" -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch "debugSymbols" } | Sort-Object LastWriteTime -Descending | Select-Object -First 1

    if (-not $fbTar) {
        Write-Host "Baixando pacote oficial mais recente do Firebird 5.0 (64-bit)..." -ForegroundColor Yellow
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $fbUrl = "https://github.com/FirebirdSQL/firebird/releases/download/v5.0.4/Firebird-5.0.4.1812-0-linux-x64.tar.gz"
        $fbName = "Firebird-5.0.4.1812-0-linux-x64.tar.gz"
        try {
            $rels = Invoke-RestMethod -Uri "https://api.github.com/repos/FirebirdSQL/firebird/releases?per_page=15" -Headers @{ "User-Agent" = "WSL-Installer" }
            $rel5 = $rels | Where-Object { $_.tag_name -match "^v5\.0" -and -not $_.prerelease } | Select-Object -First 1
            $ast5 = $rel5.assets | Where-Object { $_.name -match "^Firebird-5\.0\..*-linux-x64\.tar\.gz$" -and $_.name -notmatch "debugSymbols" } | Select-Object -First 1
            if ($ast5) { $fbUrl = $ast5.browser_download_url; $fbName = $ast5.name }
        } catch {}
        $fbOut = Join-Path $fbDir $fbName
        curl.exe -L --fail --retry 3 -o $fbOut $fbUrl
        if ($LASTEXITCODE -ne 0) { throw "Falha ao baixar o Firebird 5.0." }
        $fbTarPath = $fbOut
    }
    else {
        $fbTarPath = $fbTar.FullName
    }

    $wslFbTar = ConvertTo-WslPath $fbTarPath
    wsl.exe -d "$DistroName" -u root -- sh -c "tr -d '\r' < '$wslProjectDir/install-firebird5.sh' | bash -s -- '$wslFbTar' '$linuxUser'"
    if ($LASTEXITCODE -ne 0) { throw "Erro ao instalar o Firebird 5.0 (Codigo $LASTEXITCODE)." }
}
else {
    Write-Host "`n[5/7] Firebird 5.0 ignorado conforme opcao escolhida." -ForegroundColor DarkGray
}

# 6. Lazarus 5.0RC1 + Free Pascal 3.2.2
if (-not $SkipLazarus) {
    Write-Host "`n[6/7] Preparando e instalando Lazarus 5.0RC1 + Free Pascal 3.2.2..." -ForegroundColor Green
    $lazDir = Join-Path $InstallersDir "Lazarus-5.0RC1"
    New-Item -ItemType Directory -Force -Path $lazDir | Out-Null

    $lazFiles = @(
        @{ Name = "fpc-laz_3.2.2-210709_amd64.deb";     Url = "https://sourceforge.net/projects/lazarus/files/Lazarus%20Linux%20amd64%20DEB/Lazarus%205.0RC1/fpc-laz_3.2.2-210709_amd64.deb/download" },
        @{ Name = "fpc-src_3.2.2-210709_amd64.deb";     Url = "https://sourceforge.net/projects/lazarus/files/Lazarus%20Linux%20amd64%20DEB/Lazarus%205.0RC1/fpc-src_3.2.2-210709_amd64.deb/download" },
        @{ Name = "lazarus-project_5.0.0-0_amd64.deb"; Url = "https://sourceforge.net/projects/lazarus/files/Lazarus%20Linux%20amd64%20DEB/Lazarus%205.0RC1/lazarus-project_5.0.0-0_amd64.deb/download" }
    )

    foreach ($lf in $lazFiles) {
        $dest = Join-Path $lazDir $lf.Name
        if (-not (Test-Path $dest)) {
            Write-Host "Baixando $($lf.Name)..." -ForegroundColor Yellow
            curl.exe -L --fail --retry 3 -A "Wget/1.21" -o $dest $lf.Url
            if ($LASTEXITCODE -ne 0) { throw "Falha ao baixar $($lf.Name)." }
        }
    }

    $wslLazDir = ConvertTo-WslPath $lazDir
    wsl.exe -d "$DistroName" -u root -- sh -c "tr -d '\r' < '$wslProjectDir/install-lazarus.sh' | bash -s -- '$wslLazDir' '$linuxUser' '$wslProjectDir'"
    if ($LASTEXITCODE -ne 0) { throw "Erro ao instalar o Lazarus 5.0RC1 (Codigo $LASTEXITCODE)." }
}
else {
    Write-Host "`n[6/7] Lazarus 5.0RC1 ignorado conforme opcao escolhida." -ForegroundColor DarkGray
}

# 7. Ativacao do XRDP, cliente Remote Desktop do Windows e atalhos na Area de Trabalho
Write-Host "`n[7/7] Configurando Conexao de Area de Trabalho Remota (localhost:3390) e atalhos..." -ForegroundColor Green
wsl.exe -d "$DistroName" -u root -- sh -c "systemctl enable --now xrdp"

$tscDefault = "HKCU:\Software\Microsoft\Terminal Server Client\Default"
$tscServer  = "HKCU:\Software\Microsoft\Terminal Server Client\Servers\localhost:3390"
New-Item -Path $tscDefault -Force | Out-Null
New-Item -Path $tscServer  -Force | Out-Null
Set-ItemProperty -Path $tscDefault -Name "MRU0" -Value "localhost:3390"
Set-ItemProperty -Path $tscServer  -Name "UsernameHint" -Value $linuxUser

$desktopDir = [Environment]::GetFolderPath("Desktop")
$wsh = New-Object -ComObject WScript.Shell

$lnkDesktop = $wsh.CreateShortcut((Join-Path $desktopDir "Ubuntu 26.04 Desktop.lnk"))
$lnkDesktop.TargetPath = $LauncherBat
$lnkDesktop.WorkingDirectory = $ProjectDir
$lnkDesktop.IconLocation = "$env:SystemRoot\System32\mstsc.exe,0"
$lnkDesktop.Description = "Abrir Area de Trabalho do Ubuntu 26.04.1 LTS (XFCE + XRDP)"
$lnkDesktop.Save()

$lnkTerm = $wsh.CreateShortcut((Join-Path $desktopDir "Ubuntu 26.04 Terminal.lnk"))
$lnkTerm.TargetPath = "$env:SystemRoot\System32\wsl.exe"
$lnkTerm.Arguments = "-d $DistroName ~"
$lnkTerm.Description = "Abrir Terminal do Ubuntu 26.04.1 LTS"
$lnkTerm.Save()

if (-not $SkipLazarus) {
    $wslgExe = Join-Path $env:ProgramFiles "WSL\wslg.exe"
    if (-not (Test-Path $wslgExe)) { $wslgExe = Join-Path $env:SystemRoot "System32\wslg.exe" }
    $tempIco = Join-Path $env:LOCALAPPDATA "Temp\WSLDVCPlugin\$DistroName\lazarus.ico"
    $permIco = Join-Path $ProjectDir "lazarus-ubuntu.ico"
    if (Test-Path $tempIco) { Copy-Item -Force $tempIco $permIco }

    $lnkLaz = $wsh.CreateShortcut((Join-Path $desktopDir "Lazarus 5.0RC1 (Ubuntu).lnk"))
    $lnkLaz.TargetPath = $wslgExe
    $lnkLaz.Arguments = '-d Ubuntu-26.04 --cd "~" -- /usr/local/bin/lazarus-wslg'
    $lnkLaz.WorkingDirectory = $env:USERPROFILE
    if (Test-Path $permIco) { $lnkLaz.IconLocation = "$permIco,0" }
    $lnkLaz.Description = "Abrir Lazarus 5.0RC1 IDE direto do Ubuntu 26.04.1 LTS (WSLg)"
    $lnkLaz.Save()
}

foreach ($tempName in @("1 - Ativar WSL2.lnk", "2 - Concluir Instalacao Ubuntu Desktop.lnk", "Concluir Instalacao Ubuntu Desktop.lnk")) {
    $tempShortcut = Join-Path $desktopDir $tempName
    if (Test-Path $tempShortcut) { Remove-Item -Force $tempShortcut -ErrorAction SilentlyContinue }
}

Write-Host "`n==================================================================" -ForegroundColor Green
Write-Host " INSTALACAO CONCLUIDA COM SUCESSO!" -ForegroundColor Green
Write-Host " - Ubuntu 26.04.1 LTS armazenado em : $InstallLocation" -ForegroundColor Green
Write-Host " - Remote Desktop (XRDP)            : localhost:3390 (usuario: $linuxUser)" -ForegroundColor Cyan
if (-not $SkipFirebird) {
    Write-Host " - Firebird 5.0 (64-bit)            : localhost:3050 (SYSDBA / masterkey)" -ForegroundColor Cyan
}
if (-not $SkipLazarus) {
    Write-Host " - Lazarus 5.0RC1 + FPC 3.2.2       : Instalado (XFCE e atalho Windows)" -ForegroundColor Cyan
}
Write-Host "==================================================================" -ForegroundColor Green

Write-Host "`nAbrindo o Ubuntu Desktop agora..." -ForegroundColor Yellow
Start-Process -FilePath $LauncherBat
Read-Host "`nPressione Enter para fechar esta janela"

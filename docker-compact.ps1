<#
.SYNOPSIS
    Limpa o Docker e compacta o disco virtual (docker_data.vhdx) para liberar espaço no SSD.

.DESCRIPTION
    1. Remove o build cache (docker builder prune -a)
    2. Remove imagens não usadas por NENHUM container (docker image prune -a)
       -> containers (rodando ou parados) e volumes NÃO são apagados
    3. Para o Docker Desktop e o WSL
    4. Compacta o docker_data.vhdx com diskpart (pede elevação/UAC)
    5. Inicia o Docker Desktop novamente

.PARAMETER SkipPrune
    Pula a limpeza e só compacta o VHDX.

.PARAMETER NoRestart
    Não reinicia o Docker Desktop no final.

.EXAMPLE
    docker-compact.ps1
    docker-compact.ps1 -SkipPrune
#>
[CmdletBinding()]
param(
    [switch]$SkipPrune,
    [switch]$NoRestart
)

$ErrorActionPreference = 'Stop'

$vhdx          = Join-Path $env:LOCALAPPDATA 'Docker\wsl\disk\docker_data.vhdx'
$dockerDesktop = 'C:\Program Files\Docker\Docker\Docker Desktop.exe'

function Get-VhdxSizeGB {
    if (Test-Path $vhdx) { [math]::Round((Get-Item $vhdx).Length / 1GB, 2) } else { 0 }
}

function Get-FreeGB {
    [math]::Round((Get-PSDrive C).Free / 1GB, 2)
}

function Write-Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }

if (-not (Test-Path $vhdx)) {
    Write-Error "VHDX não encontrado em: $vhdx"
}

$sizeBefore = Get-VhdxSizeGB
$freeBefore = Get-FreeGB
Write-Host "docker_data.vhdx: $sizeBefore GB | Livre em C: $freeBefore GB" -ForegroundColor Yellow

# --- 1 e 2: limpeza dentro do Docker ---------------------------------------
if (-not $SkipPrune) {
    Write-Step 'Uso atual do Docker'
    docker system df

    Write-Step 'Removendo build cache'
    docker builder prune -a -f

    Write-Step 'Removendo imagens não usadas por nenhum container'
    docker image prune -a -f

    Write-Step 'Uso do Docker após limpeza'
    docker system df
}

# --- 3: parar Docker Desktop e WSL -----------------------------------------
Write-Step 'Parando Docker Desktop'
try {
    docker desktop stop 2>$null
} catch { }
Get-Process -Name 'Docker Desktop', 'com.docker.backend', 'com.docker.build' -ErrorAction SilentlyContinue |
    Stop-Process -Force -ErrorAction SilentlyContinue

Write-Step 'Desligando WSL'
wsl --shutdown

# espera o arquivo ser liberado
$locked = $true
for ($i = 0; $i -lt 30 -and $locked; $i++) {
    try {
        $fs = [System.IO.File]::Open($vhdx, 'Open', 'ReadWrite', 'None')
        $fs.Close()
        $locked = $false
    } catch {
        Start-Sleep -Seconds 2
    }
}
if ($locked) {
    Write-Error 'O VHDX ainda está em uso. Feche o Docker Desktop manualmente e rode de novo com -SkipPrune.'
}

# --- 4: compactar com diskpart (elevado) -----------------------------------
Write-Step 'Compactando docker_data.vhdx (aprove o pedido de administrador)'
$dpScript = Join-Path $env:TEMP 'docker-compact-diskpart.txt'
@"
select vdisk file="$vhdx"
attach vdisk readonly
compact vdisk
detach vdisk
exit
"@ | Set-Content -Path $dpScript -Encoding ASCII

$p = Start-Process -FilePath 'diskpart.exe' -ArgumentList "/s `"$dpScript`"" `
        -Verb RunAs -Wait -PassThru -WindowStyle Normal
Remove-Item $dpScript -ErrorAction SilentlyContinue

if ($p.ExitCode -ne 0) {
    Write-Warning "diskpart terminou com código $($p.ExitCode)."
}

$sizeAfter = Get-VhdxSizeGB
$freeAfter = Get-FreeGB

# --- 5: reiniciar Docker Desktop -------------------------------------------
if (-not $NoRestart -and (Test-Path $dockerDesktop)) {
    Write-Step 'Iniciando Docker Desktop'
    Start-Process $dockerDesktop
}

Write-Host ''
Write-Host '================ RESULTADO ================' -ForegroundColor Green
Write-Host ("docker_data.vhdx : {0} GB -> {1} GB" -f $sizeBefore, $sizeAfter)
Write-Host ("Livre em C:      : {0} GB -> {1} GB (+{2} GB)" -f $freeBefore, $freeAfter, [math]::Round($freeAfter - $freeBefore, 2))
Write-Host '===========================================' -ForegroundColor Green

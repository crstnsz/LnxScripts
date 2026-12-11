# Alterna o monitor 2 entre paisagem e retrato (90°).
# -Orientacao retrato|paisagem fixa o modo; sem o parâmetro, alterna.
# Se o retrato ficar de cabeça para baixo, troque $Retrato para 3 (270°).
param(
    [ValidateSet('retrato', 'paisagem', 'alternar')]
    [string]$Orientacao = 'alternar'
)

$Dispositivo = '\\.\DISPLAY2'
$Paisagem = 0
$Retrato = 1

if (-not ('MonitorRotacao.Api' -as [type])) {
    Add-Type @"
using System;
using System.Runtime.InteropServices;

namespace MonitorRotacao {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2;
        public int dmPanningWidth, dmPanningHeight;
    }

    public static class Api {
        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        public static extern int ChangeDisplaySettingsEx(string deviceName, ref DEVMODE devMode,
            IntPtr hwnd, int flags, IntPtr lParam);
    }
}
"@
}

$modo = New-Object MonitorRotacao.DEVMODE
$modo.dmSize = [Runtime.InteropServices.Marshal]::SizeOf([type][MonitorRotacao.DEVMODE])

if (-not [MonitorRotacao.Api]::EnumDisplaySettings($Dispositivo, -1, [ref]$modo)) {
    throw "Monitor $Dispositivo não encontrado."
}

$estaEmRetrato = ($modo.dmDisplayOrientation % 2) -eq 1
$novaOrientacao = switch ($Orientacao) {
    'retrato'  { $Retrato }
    'paisagem' { $Paisagem }
    default    { if ($estaEmRetrato) { $Paisagem } else { $Retrato } }
}

if ($modo.dmDisplayOrientation -eq $novaOrientacao) { return }

# Retrato <-> paisagem: troca largura e altura
if ($estaEmRetrato -ne (($novaOrientacao % 2) -eq 1)) {
    $largura = $modo.dmPelsWidth
    $modo.dmPelsWidth = $modo.dmPelsHeight
    $modo.dmPelsHeight = $largura
}

$modo.dmDisplayOrientation = $novaOrientacao
$modo.dmFields = 0x80 -bor 0x80000 -bor 0x100000   # ORIENTATION | PELSWIDTH | PELSHEIGHT

$resultado = [MonitorRotacao.Api]::ChangeDisplaySettingsEx($Dispositivo, [ref]$modo, [IntPtr]::Zero, 1, [IntPtr]::Zero)
if ($resultado -ne 0) { throw "Falha ao rotacionar $Dispositivo (código $resultado)." }

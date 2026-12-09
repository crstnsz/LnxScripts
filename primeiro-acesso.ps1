<#
.SYNOPSIS
    Mostra a hora do primeiro acesso ao Windows (inicialização, logon, retorno da suspensão e desbloqueio) por dia.

.DESCRIPTION
    Consulta o Visualizador de Eventos:
      - Inicialização ......... System, Kernel-General 12
      - Logon ................. System, Winlogon 7001
      - Retorno da suspensão .. System, Power-Troubleshooter 1
      - Desbloqueio ........... Security 4801 (exige PowerShell como administrador e a auditoria
                                "Other Logon/Logoff Events" ligada:
                                auditpol /set /subcategory:"Other Logon/Logoff Events" /success:enable)
    A coluna PrimeiroAcesso traz o menor horário entre os eventos encontrados no dia.

.PARAMETER Data
    Último dia consultado. Padrão: hoje.

.PARAMETER Dias
    Quantos dias consultar, contando para trás a partir de -Data. Padrão: 1.

.EXAMPLE
    .\primeiro-acesso.ps1

.EXAMPLE
    .\primeiro-acesso.ps1 -Dias 7

.EXAMPLE
    .\primeiro-acesso.ps1 -Data 2026-12-01 -Dias 5
#>
[CmdletBinding()]
param(
    [datetime]$Data = (Get-Date).Date,
    [ValidateRange(1, 366)]
    [int]$Dias = 1
)

function Get-PrimeiroEvento {
    param(
        [hashtable]$Filtro,
        [datetime]$Inicio,
        [datetime]$Fim
    )

    $consulta = $Filtro.Clone()
    $consulta.StartTime = $Inicio
    $consulta.EndTime = $Fim

    $evento = Get-WinEvent -FilterHashtable $consulta -Oldest -MaxEvents 1 -ErrorAction SilentlyContinue
    if ($evento) { return $evento.TimeCreated }
    return $null
}

$filtros = [ordered]@{
    Inicializacao    = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-General'; Id = 12 }
    Logon            = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Winlogon'; Id = 7001 }
    RetornoSuspensao = @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Power-Troubleshooter'; Id = 1 }
    Desbloqueio      = @{ LogName = 'Security'; Id = 4801 }
}

$podeLerSecurity = $true
try {
    Get-WinEvent -LogName Security -MaxEvents 1 -ErrorAction Stop | Out-Null
}
catch [System.UnauthorizedAccessException] {
    $podeLerSecurity = $false
}
catch {
    # Log vazio ou outro motivo: segue tentando normalmente.
}

if (-not $podeLerSecurity) {
    Write-Warning 'Sem acesso ao log Security: a coluna Desbloqueio fica vazia. Rode o PowerShell como administrador.'
}

$resultado = for ($i = $Dias - 1; $i -ge 0; $i--) {
    $inicio = $Data.Date.AddDays(-$i)
    $fim = $inicio.AddDays(1)

    $linha = [ordered]@{ Dia = $inicio.ToString('ddd dd/MM/yyyy') }
    foreach ($nome in $filtros.Keys) {
        $linha[$nome] = if ($nome -eq 'Desbloqueio' -and -not $podeLerSecurity) {
            $null
        }
        else {
            Get-PrimeiroEvento -Filtro $filtros[$nome] -Inicio $inicio -Fim $fim
        }
    }

    $horarios = @($filtros.Keys | ForEach-Object { $linha[$_] } | Where-Object { $_ })
    $linha.PrimeiroAcesso = if ($horarios) { ($horarios | Measure-Object -Minimum).Minimum } else { $null }

    foreach ($chave in @($linha.Keys)) {
        if ($linha[$chave] -is [datetime]) { $linha[$chave] = $linha[$chave].ToString('HH:mm:ss') }
    }

    [pscustomobject]$linha
}

$resultado | Format-Table -AutoSize

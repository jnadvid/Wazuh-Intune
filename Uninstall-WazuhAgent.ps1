#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Desinstalacion silenciosa del agente Wazuh.
    Compatible con Intune (campo "Uninstall command" de Win32 app).

.NOTES
    Puede ejecutarse directamente o usarse como script de Intune.
#>

$ErrorActionPreference = "SilentlyContinue"

Write-Output "Iniciando desinstalacion del agente Wazuh..."

# Parar el servicio primero
$svc = Get-Service "WazuhSvc" -ErrorAction SilentlyContinue
if ($null -ne $svc -and $svc.Status -eq "Running") {
    Stop-Service "WazuhSvc" -Force
    Start-Sleep -Seconds 5
    Write-Output "Servicio WazuhSvc detenido."
}

# Buscar GUID de instalacion en el registro
$uninstallPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
)

$found = $false
foreach ($regPath in $uninstallPaths) {
    $entries = Get-ChildItem $regPath -ErrorAction SilentlyContinue
    foreach ($entry in $entries) {
        $props = Get-ItemProperty $entry.PSPath -ErrorAction SilentlyContinue
        if ($props.DisplayName -like "*Wazuh*") {
            Write-Output "Encontrado: $($props.DisplayName) - $($props.DisplayVersion)"
            
            # Extraer GUID del PSChildName o UninstallString
            if ($entry.PSChildName -match "^\{[0-9A-Fa-f\-]+\}$") {
                $guid = $entry.PSChildName
                Write-Output "GUID: $guid"
                
                $proc = Start-Process "msiexec.exe" -ArgumentList "/x $guid /q" -Wait -PassThru -NoNewWindow
                Write-Output "msiexec retorno: $($proc.ExitCode)"
                $found = $true
                break
            }
        }
    }
    if ($found) { break }
}

if (-not $found) {
    Write-Output "No se encontro instalacion de Wazuh en el registro. Puede ya estar desinstalado."
}

# Limpiar directorio residual si existe
$agentDir = "C:\Program Files (x86)\ossec-agent"
if (Test-Path $agentDir) {
    Remove-Item $agentDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Output "Directorio residual eliminado: $agentDir"
}

Write-Output "Desinstalacion completada."
exit 0

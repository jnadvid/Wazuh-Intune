#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Script de DETECCION para Microsoft Intune.
    Determina si el agente Wazuh esta instalado y operativo.

.DESCRIPTION
    Intune ejecuta este script para decidir si necesita re-ejecutar el despliegue.
    Exit 0 = instalado correctamente (Intune NO re-ejecuta el deploy).
    Exit 1 = no instalado o defectuoso (Intune ejecuta el deploy).

    Criterios de exito:
    - Ejecutable ossec-agent.exe presente
    - Servicio WazuhSvc existe y esta en estado Running

.NOTES
    Este script va en el campo "Detection script" de la aplicacion Win32 en Intune.
    NO modifica nada en el sistema. Solo lee estado.
#>

$exitCode = 1  # Asumir no instalado por defecto

try {
    # Verificar presencia del ejecutable principal
    $agentPath = "C:\Program Files (x86)\ossec-agent\ossec-agent.exe"
    if (-not (Test-Path $agentPath)) {
        Write-Output "DETECTION: ossec-agent.exe no encontrado."
        exit 1
    }

    # Verificar que el servicio existe y esta Running
    $svc = Get-Service "WazuhSvc" -ErrorAction SilentlyContinue
    if ($null -eq $svc) {
        Write-Output "DETECTION: Servicio WazuhSvc no encontrado."
        exit 1
    }

    if ($svc.Status -ne "Running") {
        Write-Output "DETECTION: WazuhSvc existe pero estado es $($svc.Status)."
        exit 1
    }

    # Todo correcto
    Write-Output "DETECTION: Agente Wazuh instalado y Running. OK."
    exit 0

} catch {
    Write-Output "DETECTION: Error durante la verificacion: $_"
    exit 1
}

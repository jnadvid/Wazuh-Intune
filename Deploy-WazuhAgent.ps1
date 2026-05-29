#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Despliegue automatizado del agente Wazuh - Compatible con Microsoft Intune
    Quantum Security SL - OT/SOC Deployment Toolkit

.DESCRIPTION
    Script unificado que descarga, instala, registra y verifica el agente Wazuh.
    Diseñado para ejecucion silenciosa via Intune (SYSTEM context, 64-bit PowerShell).
    Incluye deteccion de instalacion previa, reintentos y logging estructurado.

.PARAMETER WazuhManager
    IP o FQDN del servidor Wazuh Manager. OBLIGATORIO.

.PARAMETER WazuhVersion
    Version del agente a instalar. Por defecto: 4.13.0-1

.PARAMETER WazuhGroup
    Grupo de agente en Wazuh Manager. Por defecto: "windows-endpoints"

.PARAMETER WazuhAgentName
    Nombre del agente. Por defecto: nombre del equipo (hostname).

.PARAMETER RegistrationPassword
    Password de registro si el manager lo requiere. Opcional.

.PARAMETER LogPath
    Ruta del fichero de log. Por defecto: C:\ProgramData\Wazuh\deploy.log

.EXAMPLE
    # Prueba en un solo equipo (ejecutar como Administrador):
    .\Deploy-WazuhAgent.ps1 -WazuhManager "192.168.1.100" -WazuhGroup "prueba-intune"

.EXAMPLE
    # Despliegue con todas las opciones:
    .\Deploy-WazuhAgent.ps1 -WazuhManager "wazuh.empresa.com" -WazuhVersion "4.13.0-1" -WazuhGroup "m365-managed" -RegistrationPassword "SecretPass123"

.NOTES
    Version:    2.0
    Autor:      Quantum Security SL
    Plataforma: Windows 10/11, Windows Server 2016/2019/2022/2025
    Contexto:   SYSTEM (Intune) o Administrador (local)
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$WazuhManager,

    [Parameter(Mandatory = $false)]
    [string]$WazuhVersion = "4.13.0-1",

    [Parameter(Mandatory = $false)]
    [string]$WazuhGroup = "windows-endpoints",

    [Parameter(Mandatory = $false)]
    [string]$WazuhAgentName = $env:COMPUTERNAME,

    [Parameter(Mandatory = $false)]
    [string]$RegistrationPassword = "",

    [Parameter(Mandatory = $false)]
    [string]$LogPath = "C:\ProgramData\WazuhDeploy\deploy.log"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ---------------------------------------------------------------------------
# FUNCIONES DE LOGGING
# ---------------------------------------------------------------------------

function Write-Log {
    param(
        [string]$Message,
        [ValidateSet("INFO", "WARN", "ERROR", "OK")]
        [string]$Level = "INFO"
    )
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logLine   = "[$timestamp][$Level] $Message"
    
    $logDir = Split-Path $LogPath -Parent
    if (-not (Test-Path $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    
    Add-Content -Path $LogPath -Value $logLine -Encoding UTF8
    
    switch ($Level) {
        "ERROR" { Write-Host $logLine -ForegroundColor Red }
        "WARN"  { Write-Host $logLine -ForegroundColor Yellow }
        "OK"    { Write-Host $logLine -ForegroundColor Green }
        default { Write-Host $logLine }
    }
}

function Exit-WithCode {
    param([int]$Code, [string]$Reason)
    if ($Code -eq 0) {
        Write-Log "Finalizacion correcta: $Reason" -Level "OK"
    } else {
        Write-Log "Finalizacion con error ($Code): $Reason" -Level "ERROR"
    }
    Write-Log "=================================================="
    exit $Code
}

# ---------------------------------------------------------------------------
# INICIO
# ---------------------------------------------------------------------------

Write-Log "=================================================="
Write-Log "Wazuh Agent Deployment - Quantum Security SL"
Write-Log "Equipo      : $env:COMPUTERNAME"
Write-Log "Manager     : $WazuhManager"
Write-Log "Version     : $WazuhVersion"
Write-Log "Grupo       : $WazuhGroup"
Write-Log "Nombre      : $WazuhAgentName"
Write-Log "Usuario     : $([System.Security.Principal.WindowsIdentity]::GetCurrent().Name)"
Write-Log "OS          : $((Get-WmiObject Win32_OperatingSystem).Caption)"
Write-Log "=================================================="

# ---------------------------------------------------------------------------
# DETECCION DE INSTALACION PREVIA
# ---------------------------------------------------------------------------

$wazuhInstalled = $false
$installedVersion = ""

try {
    $installed = Get-ItemProperty HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\* `
        -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like "*Wazuh*" }
    
    if ($null -ne $installed) {
        $wazuhInstalled = $true
        $installedVersion = $installed.DisplayVersion
        Write-Log "Agente Wazuh ya instalado. Version detectada: $installedVersion" -Level "WARN"
    }
} catch {
    Write-Log "No se pudo consultar el registro de instalacion: $_" -Level "WARN"
}

if ($wazuhInstalled) {
    # Verificar si el servicio esta corriendo
    $svc = Get-Service "WazuhSvc" -ErrorAction SilentlyContinue
    if ($null -ne $svc -and $svc.Status -eq "Running") {
        Write-Log "El agente ya esta instalado y el servicio esta activo. Salida sin cambios." -Level "OK"
        Exit-WithCode 0 "Instalacion previa detectada y operativa"
    } else {
        Write-Log "Agente instalado pero servicio inactivo. Intentando arrancar..." -Level "WARN"
        try {
            Start-Service "WazuhSvc" -ErrorAction Stop
            Write-Log "Servicio WazuhSvc arrancado correctamente." -Level "OK"
            Exit-WithCode 0 "Servicio arrancado sobre instalacion previa"
        } catch {
            Write-Log "No se pudo arrancar el servicio: $_. Continuando con reinstalacion..." -Level "WARN"
        }
    }
}

# ---------------------------------------------------------------------------
# DESCARGA DEL INSTALADOR
# ---------------------------------------------------------------------------

$msiUrl      = "https://packages.wazuh.com/4.x/windows/wazuh-agent-$WazuhVersion.msi"
$msiPath     = "$env:TEMP\wazuh-agent-$WazuhVersion.msi"
$maxRetries  = 3
$retryDelay  = 10

Write-Log "Descargando instalador desde: $msiUrl"

$downloaded = $false
for ($attempt = 1; $attempt -le $maxRetries; $attempt++) {
    try {
        Write-Log "Intento de descarga $attempt/$maxRetries..."
        
        # Forzar TLS 1.2 (necesario en algunos Windows Server)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        
        $wc = New-Object System.Net.WebClient
        $wc.DownloadFile($msiUrl, $msiPath)
        
        if ((Test-Path $msiPath) -and (Get-Item $msiPath).Length -gt 1MB) {
            Write-Log "Descarga completada. Tamano: $([Math]::Round((Get-Item $msiPath).Length / 1MB, 1)) MB" -Level "OK"
            $downloaded = $true
            break
        } else {
            Write-Log "Fichero descargado pero tamano sospechoso. Reintentando..." -Level "WARN"
        }
    } catch {
        Write-Log "Error en descarga (intento $attempt): $_" -Level "WARN"
        if ($attempt -lt $maxRetries) {
            Start-Sleep -Seconds $retryDelay
        }
    }
}

if (-not $downloaded) {
    Exit-WithCode 1 "No se pudo descargar el instalador tras $maxRetries intentos"
}

# ---------------------------------------------------------------------------
# INSTALACION SILENCIOSA
# ---------------------------------------------------------------------------

Write-Log "Iniciando instalacion silenciosa del agente..."

$msiArgs = @(
    "/i", "`"$msiPath`"",
    "/q",
    "WAZUH_MANAGER=`"$WazuhManager`"",
    "WAZUH_REGISTRATION_SERVER=`"$WazuhManager`"",
    "WAZUH_AGENT_GROUP=`"$WazuhGroup`"",
    "WAZUH_AGENT_NAME=`"$WazuhAgentName`""
)

if ($RegistrationPassword -ne "") {
    $msiArgs += "WAZUH_REGISTRATION_PASSWORD=`"$RegistrationPassword`""
    Write-Log "Password de registro incluida en los argumentos."
}

try {
    $process = Start-Process -FilePath "msiexec.exe" `
        -ArgumentList $msiArgs `
        -Wait -PassThru -NoNewWindow
    
    $exitCode = $process.ExitCode
    Write-Log "msiexec finalizo con codigo: $exitCode"
    
    # Codigos de exito conocidos de MSI
    if ($exitCode -eq 0) {
        Write-Log "Instalacion completada correctamente." -Level "OK"
    } elseif ($exitCode -eq 3010) {
        Write-Log "Instalacion completada. Se requiere reinicio del sistema." -Level "WARN"
    } else {
        Exit-WithCode $exitCode "msiexec retorno codigo de error: $exitCode"
    }
} catch {
    Exit-WithCode 1 "Error al ejecutar msiexec: $_"
} finally {
    # Limpiar el instalador temporal
    if (Test-Path $msiPath) {
        Remove-Item $msiPath -Force -ErrorAction SilentlyContinue
        Write-Log "Fichero MSI temporal eliminado."
    }
}

# ---------------------------------------------------------------------------
# ESPERA Y ARRANQUE DEL SERVICIO
# ---------------------------------------------------------------------------

Write-Log "Esperando a que el servicio WazuhSvc este disponible..."

$maxWait   = 90
$elapsed   = 0
$svcReady  = $false

while ($elapsed -lt $maxWait) {
    $svc = Get-Service "WazuhSvc" -ErrorAction SilentlyContinue
    if ($null -ne $svc) {
        $svcReady = $true
        Write-Log "Servicio WazuhSvc detectado. Estado actual: $($svc.Status)" -Level "OK"
        break
    }
    Start-Sleep -Seconds 5
    $elapsed += 5
    Write-Log "Esperando servicio... ($elapsed segundos)"
}

if (-not $svcReady) {
    Exit-WithCode 1 "El servicio WazuhSvc no aparecio tras $maxWait segundos"
}

# Configurar arranque automatico y arrancar
try {
    Set-Service "WazuhSvc" -StartupType Automatic
    Write-Log "Tipo de inicio configurado como Automatico."
    
    $svc = Get-Service "WazuhSvc"
    if ($svc.Status -ne "Running") {
        Start-Service "WazuhSvc" -ErrorAction Stop
        Write-Log "Servicio WazuhSvc arrancado." -Level "OK"
    } else {
        Write-Log "Servicio WazuhSvc ya estaba en ejecucion." -Level "OK"
    }
} catch {
    Exit-WithCode 1 "No se pudo arrancar el servicio WazuhSvc: $_"
}

# ---------------------------------------------------------------------------
# VERIFICACION FINAL
# ---------------------------------------------------------------------------

Start-Sleep -Seconds 10

$svc = Get-Service "WazuhSvc" -ErrorAction SilentlyContinue

if ($null -ne $svc -and $svc.Status -eq "Running") {
    Write-Log "VERIFICACION FINAL: Agente Wazuh instalado y operativo." -Level "OK"
    Write-Log "Manager    : $WazuhManager"
    Write-Log "Grupo      : $WazuhGroup"
    Write-Log "Nombre     : $WazuhAgentName"
    
    # Intentar leer la version instalada del registro
    try {
        $regPath = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall"
        $wazuhReg = Get-ChildItem $regPath | Get-ItemProperty |
            Where-Object { $_.DisplayName -like "*Wazuh*" } | Select-Object -First 1
        if ($wazuhReg) {
            Write-Log "Version instalada: $($wazuhReg.DisplayVersion)" -Level "OK"
        }
    } catch {
        # No critico
    }
    
    Exit-WithCode 0 "Despliegue completado con exito"
} else {
    $status = if ($null -ne $svc) { $svc.Status } else { "NO ENCONTRADO" }
    Exit-WithCode 1 "El servicio WazuhSvc no esta Running tras la instalacion. Estado: $status"
}

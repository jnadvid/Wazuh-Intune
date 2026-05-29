# Wazuh Agent — Microsoft Intune Deployment

Despliegue automatizado del agente Wazuh en entornos Windows gestionados con Microsoft Intune / Entra ID.

**Quantum Security SL** — OT/SOC Deployment Toolkit

---

## Scripts incluidos

| Fichero | Uso en Intune | Descripción |
|---------|--------------|-------------|
| `Deploy-WazuhAgent.ps1` | Install command | Descarga, instala, registra y arranca el agente |
| `Detect-WazuhAgent.ps1` | Detection script | Comprueba si el agente está instalado y operativo |
| `Uninstall-WazuhAgent.ps1` | Uninstall command | Desinstalación silenciosa |

---

## Prueba rápida en un solo equipo

Abre PowerShell como **Administrador** y ejecuta:

```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force

.\Deploy-WazuhAgent.ps1 `
    -WazuhManager "192.168.1.100" `
    -WazuhGroup "prueba-intune"
```

Log generado en: `C:\ProgramData\WazuhDeploy\deploy.log`

Para simular la detección de Intune:

```powershell
.\Detect-WazuhAgent.ps1
echo "Exit code: $LASTEXITCODE"
# 0 = instalado OK | 1 = no instalado o defectuoso
```

---

## Parámetros de Deploy-WazuhAgent.ps1

| Parámetro | Obligatorio | Por defecto | Descripción |
|-----------|-------------|-------------|-------------|
| `-WazuhManager` | Sí | — | IP o FQDN del Wazuh Manager |
| `-WazuhVersion` | No | `4.13.0-1` | Versión del agente |
| `-WazuhGroup` | No | `windows-endpoints` | Grupo en Wazuh |
| `-WazuhAgentName` | No | hostname | Nombre del agente |
| `-RegistrationPassword` | No | — | Password de registro si el manager lo requiere |
| `-LogPath` | No | `C:\ProgramData\WazuhDeploy\deploy.log` | Ruta del log |

---

## Despliegue masivo via Intune (Win32 App)

### 1. Empaquetar con IntuneWinAppUtil

```cmd
IntuneWinAppUtil.exe -c ".\scripts" -s "Deploy-WazuhAgent.ps1" -o ".\output"
```

Descarga: https://github.com/Microsoft/Microsoft-Win32-Content-Prep-Tool

### 2. Crear App en Intune admin center

`Apps → Windows → Add → Windows app (Win32)`

**Install command:**
```
powershell.exe -ExecutionPolicy Bypass -NoProfile -NonInteractive -File "Deploy-WazuhAgent.ps1" -WazuhManager "TU_IP_MANAGER" -WazuhGroup "m365-managed"
```

**Uninstall command:**
```
powershell.exe -ExecutionPolicy Bypass -NoProfile -NonInteractive -File "Uninstall-WazuhAgent.ps1"
```

**Install behavior:** `System`

**Detection rule:** Custom script → subir `Detect-WazuhAgent.ps1` (Run as 64-bit: Yes)

### 3. Asignar a grupos

Para piloto controlado: crear un grupo Entra ID con 5-10 equipos, asignar como **Required**, validar en `Apps → Monitor → App install status`, y después ampliar al resto.

---

## Requisitos

- Windows 10/11, Server 2016/2019/2022/2025
- Entra ID joined (Hybrid o Pure Cloud) + Intune enrolled
- Puerto **1514/TCP** y **1515/TCP** hacia el Wazuh Manager
- Acceso HTTPS a `packages.wazuh.com` desde los endpoints

### Verificar conectividad antes del despliegue

```powershell
Test-NetConnection -ComputerName TU_WAZUH_MANAGER -Port 1514
Test-NetConnection -ComputerName TU_WAZUH_MANAGER -Port 1515
```

---

## Proxy corporativo

Si los endpoints usan proxy, añadir al inicio del script de despliegue:

```powershell
[System.Net.WebRequest]::DefaultWebProxy = New-Object System.Net.WebProxy("http://proxy.empresa.com:8080")
[System.Net.WebRequest]::DefaultWebProxy.Credentials = [System.Net.CredentialCache]::DefaultCredentials
```

---

## Troubleshooting

**Log del despliegue:** `C:\ProgramData\WazuhDeploy\deploy.log`

**Log de Intune en el endpoint:** `C:\ProgramData\Microsoft\IntuneManagementExtension\Logs\IntuneManagementExtension.log`

**Log del agente Wazuh:** `C:\Program Files (x86)\ossec-agent\ossec.log`

| Exit code | Significado |
|-----------|-------------|
| 0 | Instalación correcta o ya instalado y operativo |
| 1 | Error (ver log) |
| 3010 | Correcto, requiere reinicio |

---

## Compatibilidad

Probado con Wazuh 4.x. Ajusta `-WazuhVersion` según la versión de tu manager.
La compatibilidad manager ≥ agente está garantizada por Wazuh; no instales un agente más nuevo que el manager.

---

## Licencia

MIT — José Israel Nadal Vidal

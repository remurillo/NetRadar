# NetRadar

<p>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GNU%20GPLv3-10b981.svg" alt="Licencia: GNU GPLv3" /></a>
  <a href="https://cucusoftware.com/netradar/"><img src="https://img.shields.io/badge/Web-cucusoftware.com%2Fnetradar-38bdf8.svg" alt="Web oficial" /></a>
  <img src="https://img.shields.io/badge/Linux-Ubuntu%20%7C%20Debian%20%7C%20Fedora%20(.deb%20%7C%20.rpm)-02569B.svg" alt="Linux: Ubuntu, Debian y Fedora" />
  <a href="https://github.com/remurillo/NetRadar/actions/workflows/ci-compatibility.yml"><img src="https://github.com/remurillo/NetRadar/actions/workflows/ci-compatibility.yml/badge.svg" alt="CI &amp; Linux Compatibility" /></a>
</p>

Aplicación de escritorio Open Source (GNU GPLv3) para **Ubuntu, Debian y Fedora** desarrollada en **Flutter** por [Cucu Software](https://cucusoftware.com/) para monitorizar dispositivos conectados a tu red local (Wi-Fi y Ethernet) con un **radar interactivo en tiempo real**, detección de intrusos, alertas multi-canal y control remoto SSH de equipos Linux.

![NetRadar — Pantalla principal del radar](docs/screenshots/main_radar.png)

## Características principales

### Radar interactivo y vigilancia en segundo plano
- **Radar en tiempo real (60 FPS)**: visualiza el router en el centro y todos los dispositivos distribuidos en anillos con separación automática anti-solapamiento, zoom/arrastre (`InteractiveViewer`) y escaneo en un `Isolate` de fondo sin bloquear la interfaz.
- **Tarjetas KPI clicables**: filtra el radar en un clic para ver solo **Online**, **Autorizados**, **Intrusos activos** u **Offline conocidos**.
- **Pulso visual al conectarse**: cuando un dispositivo pasa de desconectado (gris) a conectado, parpadea con un doble anillo expansivo y muestra la insignia temporal **`● CONECTADO`**.
- **Bandeja del sistema nativa (Ubuntu / GNOME)**: al pulsar la **X**, NetRadar se oculta en el icono de la barra superior (`libayatana-appindicator3`) y continúa vigilando 24/7. Es instancia única y permite arrancar automáticamente con Ubuntu (opcionalmente minimizado con `--minimized`).

### Descubrimiento de red e identificación inteligente
- **Escaneo nativo en Linux sin `sudo`**: barrido ARP/UDP por bloques + tabla de vecinos del kernel (`ip neigh` / `/proc/net/arp`) + `ping` dirigido. Soporta opcionalmente `nmap` y `arp-scan`.
- **Herramienta «Identificar»**: obtiene huella del sistema operativo por **TTL + latencia**, consulta **mDNS / Bonjour** (`avahi`), **NetBIOS** (`UDP 137`), banners HTTP y puertos característicos (Apple iOS/AirPlay, Windows SMB/RDP, Chromecast, Alexa, cámaras RTSP, SSH, etc.).
- **Detector de rotación de MAC privada**: cuando aparece un dispositivo desconocido con MAC aleatoria, correlaciona desconexiones recientes, IP reutilizada y categoría móvil para sugerir qué dispositivo conocido podría ser y **actualizar su MAC en 1 clic** sin perder historial ni configuración.
- **Herramientas integradas**: Ping, escaneo rápido de puertos TCP y **Wake-on-LAN (WoL)**.

### Gestión de dispositivos, importación y exportación
- **Lista blanca completa (CRUD)**: buscador, filtros por estado y categoría, notas, marca de dispositivo crítico e indicadores discretos en el panel lateral.
- **Importar y exportar**: exportación a **JSON** (`netradar_devices_v1`) y **CSV**; importación con vista previa y opción de combinar o reemplazar desde **JSON**, **CSV** o listas de texto plano con direcciones MAC.

### Alertas multi-canal configurables
- **Canales soportados**: **Telegram** (Bot API), **Correo SMTP** (STARTTLS/SSL) y **notificaciones de escritorio de Ubuntu** (`notify-send`), cada uno con botón de prueba.
- **Alertas de intrusos y dispositivos críticos**: con enfriamiento anti-spam (cooldown) configurable por MAC.
- **Avisos individuales por dispositivo**: activa avisos cuando un equipo concreto se **conecta** o **desconecta**, eligiendo únicamente entre los canales configurados y activos en Ajustes.

### Monitorización y control remoto SSH (equipos Linux / Ubuntu)
- **Aviso amarillo de actualizaciones en el radar**: comprueba actualizaciones pendientes por SSH (sin necesidad de `sudo` en Ubuntu/Debian `apt-check`, Fedora `dnf` o Arch `checkupdates`) con intervalo global configurable en Ajustes (`15 min` a `24 h`) e insignia `↑N` junto al icono del equipo.
- **Alertas por umbral de actualizaciones**: configura por dispositivo un límite (ej. `≥ 10` updates) para recibir aviso por tus canales activos (máximo 1 cada 24 h hasta que se actualice).
- **Estado y activación de `unattended-upgrades`**: detecta si está activo, desactivado o no instalado en equipos Ubuntu y permite instalarlo/activarlo desde terminal SSH.
- **Actualización en 1 clic con vista previa y consola en tiempo real**: muestra previamente los paquetes exactos que se actualizarán, ejecuta la actualización en vivo dentro de NetRadar (o abre terminal interactiva) y verifica el estado final automáticamente.
- **Terminal SSH, Reiniciar y Apagar**: acceso directo en tu terminal de Ubuntu (`ptyxis`, `gnome-terminal`, `kgx`, `konsole`, etc.) y órdenes de reinicio/apagado remoto con confirmación.

### Privacidad
- Todas tus credenciales (Telegram, SMTP), lista de dispositivos e historial se guardan **exclusivamente** en `~/.config/net_radar/`, nunca dentro del repositorio.

---

## Compatibilidad Linux verificada automáticamente (CI)

Cada publicación y cada semana se verifica automáticamente la instalación y resolución de librerías (`ldd`, `.desktop` e iconos) en contenedores limpios:

| Distribución | Formato | Arquitectura | Estado CI |
|---|---|---|---|
| **Ubuntu 24.04 LTS / 26.04 LTS** *(y derivadas: Mint, Pop!_OS…)* | `.deb` | `amd64` | Verificada |
| **Debian 12 (Bookworm) / Debian 13 (Trixie)** | `.deb` | `amd64` | Verificada |
| **Fedora 41 / Fedora 42** *(y derivadas RPM)* | `.rpm` | `x86_64` | Verificada |

## Instalación rápida (Ubuntu, Debian y Fedora)

El instalador oficial detecta automáticamente si tu sistema usa `apt` (`.deb`) o `dnf` (`.rpm`) y verifica la suma SHA-256:

```bash
curl -fsSL https://cucusoftware.com/netradar/install.sh | sudo bash
```

### Instalación manual desde paquete `.deb` o `.rpm`

```bash
# Ubuntu / Debian
sudo apt install ./dist/netradar_1.0.0_amd64.deb

# Fedora / RHEL
sudo dnf install ./dist/netradar-1.0.0-1.x86_64.rpm
```

Una vez instalado, puedes abrir **NetRadar** desde el menú de aplicaciones o ejecutando `netradar` en la terminal.

## Compilar desde código fuente

### Dependencias en Ubuntu

```bash
sudo apt install clang cmake ninja-build pkg-config \
  libgtk-3-dev libayatana-appindicator3-dev \
  libnotify-bin iproute2 iputils-ping openssh-client avahi-utils
```

### Ejecutar en desarrollo

```bash
flutter pub get
flutter run -d linux
```

### Compilar release y generar paquetes `.deb` y `.rpm`

```bash
flutter build linux --release
./linux/build_deb.sh
./linux/build_rpm.sh
```

Los paquetes generados quedarán en `dist/netradar_<version>_amd64.deb` y `dist/netradar-<version>-1.x86_64.rpm`.

### *(Opcional)* Permisos sin contraseña en equipos remotos SSH

Para usar **Reiniciar / Apagar** o **Actualizar en 1 clic** sin introducir clave `sudo` en un equipo Linux remoto de tu red local:

```bash
# Reinicio y apagado remoto
echo "<usuario> ALL=(ALL) NOPASSWD: /sbin/reboot, /sbin/poweroff" | sudo tee /etc/sudoers.d/netradar-power && sudo chmod 440 /etc/sudoers.d/netradar-power

# Actualización en 1 clic (solo apt-get update y apt-get -y upgrade)
echo "<usuario> ALL=(ALL) NOPASSWD: /usr/bin/apt-get update, /usr/bin/apt-get -y upgrade" | sudo tee /etc/sudoers.d/netradar-updates && sudo chmod 440 /etc/sudoers.d/netradar-updates
```

## Web oficial y licencia

- **Web y descargas:** [cucusoftware.com/netradar/](https://cucusoftware.com/netradar/)
- **Licencia:** Software libre distribuido bajo **GNU General Public License v3.0 (`GPL-3.0-only`)**. Consulta el archivo [LICENSE](LICENSE) para más detalles.

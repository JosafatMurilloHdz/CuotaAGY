<div align="center">

<a href="https://github.com/JosafatMurilloHdz/CuotaAGY">
  <img src="assets/logo.png" alt="Logo de CuotaAGY" width="116" />
</a>

# CuotaAGY

**Statusline inteligente + panel vivo TrueColor con mascota procedural para Antigravity CLI (`agy`)**

Tu asistente `agy` con personalidad propia: cuotas Gemini `5h` / `7d` en vivo, telemetría completa<br/>
y una mascota que reacciona a cada herramienta, error y celebración.

<p>
  <a href="https://github.com/JosafatMurilloHdz/CuotaAGY/releases/latest">
    <img src="https://img.shields.io/github/v/release/JosafatMurilloHdz/CuotaAGY?label=release&style=for-the-badge&color=A155F4&labelColor=161B22" alt="Última release" />
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/licencia-MIT-3FC1C3?style=for-the-badge&labelColor=161B22" alt="Licencia MIT" />
  </a>
  <img src="https://img.shields.io/badge/plataforma-Windows-4285F4?style=for-the-badge&labelColor=161B22" alt="Windows" />
  <img src="https://img.shields.io/badge/node-%E2%89%A518-34A853?style=for-the-badge&labelColor=161B22" alt="Node 18+" />
</p>

<p>
  <img src="https://img.shields.io/badge/terminales-Windows%20Terminal%20%C2%B7%20Orca%20%C2%B7%20Warp%20%C2%B7%20Zed%20%C2%B7%20VSCode-8B5CF6?style=flat-square&labelColor=161B22" alt="Terminales compatibles" />
</p>

<p>
  <a href="#-características">Características</a> &nbsp;·&nbsp;
  <a href="#-instalación-rápida">Instalación</a> &nbsp;·&nbsp;
  <a href="#-uso">Uso</a> &nbsp;·&nbsp;
  <a href="#-atajos-del-panel">Atajos</a> &nbsp;·&nbsp;
  <a href="#-actualizaciones-y-releases">Actualizaciones</a> &nbsp;·&nbsp;
  <a href="#-solución-de-problemas">Solución de problemas</a>
</p>

<br/>

<img src="assets/banner.png" alt="CuotaAGY — Panel vivo y telemetría de cuotas para agy" width="100%" />

<sub><i>Panel vivo TrueColor con cuotas <code>5h</code>/<code>7d</code> sincronizadas en tiempo real y mascota AgyPet reactiva.</i></sub>

</div>

<br/>

---

## ✨ ¿Qué es CuotaAGY?

**CuotaAGY** potencia a [Antigravity CLI](https://antigravity.google) (`agy`) integrando dos componentes ligeros que trabajan en conjunto:

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📊 Statusline informativo</h3>
      <p>Siempre visible dentro de tu sesión de <code>agy</code>: muestra proyecto, rama Git, modelo, <code>effort</code>, costo, contexto y cuota sin estorbar. Se adapta automáticamente a 1 línea cuando el panel lateral está abierto.</p>
    </td>
    <td width="50%" valign="top">
      <h3>🐾 Panel vivo TrueColor (~12 FPS)</h3>
      <p>Se abre automáticamente en un split derecho con <b>AgyPet</b>, una mascota procedural que refleja el estado real de tu agente: duerme en reposo, suda si la cuota baja, delega tareas y celebra con confeti al terminar.</p>
    </td>
  </tr>
</table>

> [!NOTE]
> Las cuotas **`5h`** y **`7d`** se sincronizan **en vivo entre todas tus terminales y paneles abiertos** mediante caché global, incluso si trabajas en proyectos distintos al mismo tiempo.

---

## 🎭 Características

<table>
  <tr>
    <td width="50%" valign="top">
      <b>🐾 Mascota AgyPet (20 moods)</b><br/>
      Estados reales mapeados a la actividad de <code>agy</code>: <code>Sleeping</code>, <code>Working</code>, <code>Thinking</code>, <code>Error</code>, <code>Delegating</code>, <code>Done</code> (con confeti) y más.
    </td>
    <td width="50%" valign="top">
      <b>📊 Cuotas sincronizadas en vivo</b><br/>
      Medidores <code>5h</code> y <code>7d</code> con cuenta regresiva, actualizados al instante en todos tus paneles vía caché global.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>🪟 Split automático inteligente</b><br/>
      Al ejecutar <code>agy</code>, el panel se abre solo en un split derecho (Windows Terminal, Orca y Warp) y <b>se cierra solo</b> al salir.
    </td>
    <td width="50%" valign="top">
      <b>🧵 Multi-sesión aislada</b><br/>
      Trabaja en varios proyectos o hilos en paralelo sin mezclar estados; cada panel sigue exclusivamente a su sesión.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>🖱️ Interactivo (ratón + teclado)</b><br/>
      Soporta clics SGR y atajos directos para cambiar skin, alternar vista, recargar cuotas, poner audífonos, bailar o activar el modo demo.
    </td>
    <td width="50%" valign="top">
      <b>🧠 Telemetría completa</b><br/>
      Rama Git, <code>cycle_mode</code>, modelo + <code>effort</code>, costo y subagentes, uso de contexto, hit de caché, <code>⚠compact</code>, sandbox, <code>vim</code>, tareas y artefactos.
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <b>🎨 4 skins intercambiables en vivo</b><br/>
      Cambia la apariencia en cualquier momento sin reiniciar tu sesión desde el panel o con <code>agy-skin</code>.
    </td>
    <td width="50%" valign="top">
      <b>⚡ Bajo consumo</b><br/>
      Lectura incremental de <code>transcript.jsonl</code>, <i>Synchronized Output</i> sin parpadeo y ahorro automático a ~3.5 FPS en reposo.
    </td>
  </tr>
</table>

### 🎨 Skins incluidas

| Skin | Estilo | Comando rápido |
| :--- | :--- | :--- |
| **`classic`** | Arco multicolor estilo Google | `agy-skin classic` |
| **`dark`** | Grafito sobrio de alto contraste | `agy-skin dark` |
| **`gemini`** | Estrella multicolor animada | `agy-skin gemini` |
| **`cat`** | Gato pixel-art con audífonos | `agy-skin cat` |

---

## ⚙️ Requisitos

- **Windows** con **Node.js 18+** disponible en el `PATH`.
- **Antigravity CLI (`agy`)** instalado.
- **Terminal recomendada:** **Windows Terminal**, **Orca** o **Warp** (con soporte de split automático). También compatible con **Zed**, **VS Code**, **Cursor** y **Windsurf**.

---

## 🚀 Instalación rápida

Descarga [`Instalar-CuotaAGY.ps1`](Instalar-CuotaAGY.ps1) (o la última release desde [Releases](https://github.com/JosafatMurilloHdz/CuotaAGY/releases/latest)) y ejecuta desde PowerShell en la carpeta donde lo guardaste:

```powershell
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1
```

El instalador configura todo de forma automática y segura:

1. Extrae los scripts en `%USERPROFILE%\.gemini\antigravity-cli\` (respaldando cualquier `statusline.js` previo distinto).
2. Registra el bloque `statusLine` en el `settings.json` de Antigravity CLI.
3. Agrega las funciones `agy`, `agy-panel`, `agy-skin` y `agy-sl` a tu perfil de PowerShell.
4. Registra el atajo <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>P</kbd> en Windows Terminal, VS Code, Cursor, Windsurf, Zed, Warp y Alacritty (creando respaldo `.cuotaagy.bak` de cada archivo modificado).

> [!TIP]
> Al terminar, cierra y reabre tu terminal (o ejecuta `. $PROFILE`) y corre `agy` para ver el panel en acción.

<details>
<summary><b>Opciones avanzadas del instalador y desinstalación</b></summary>

```powershell
# Opciones del instalador
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -NoProfile          # no modificar $PROFILE
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -NoTerminalShortcut # sin registrar Ctrl+Alt+P
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -NoHotkeyDaemon     # sin listener global de teclado
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -InstallDir "C:\ruta"

# Desinstalación completa y limpia
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -Uninstall
```

</details>

---

## 🕹️ Uso

| Comando | Descripción |
| :--- | :--- |
| `agy` | Inicia `agy` + su panel vivo **automático en split derecho** (WT/Orca/Warp). Si el split no puede confirmarse, pregunta antes de abrir una ventana dedicada. Se cierra solo al salir. |
| `agy --no-panel` | Abre `agy` sin lanzar el panel automático. |
| `agy-panel` | Abre el panel manualmente en cualquier terminal o split y se **reengancha** a la sesión activa de `agy` en ese directorio (acepta `--full`, `--mini`, `--demo`, `--skin ...`). |
| `agy-skin classic\|dark\|gemini\|cat` | Cambia la skin desde la terminal. |
| `agy-sl box\|minimal` | Elige el estilo del statusline cuando el panel está cerrado (`box` = recuadro con mini-mascota; `minimal` = 2 líneas). |
| <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>P</kbd> | Abre o reabre el panel grande desde casi cualquier terminal. |

> Los subcomandos no interactivos (`agy usage`, `agy models`, `agy mcp ...`, `agy -p "..."`) pasan directo a `agy` sin abrir el panel.

---

## ⌨️ Atajos del panel

| Acción | Teclado | Clic en el panel |
| :--- | :--- | :--- |
| Rotar skin (Classic → Dark → Gemini → Gato) | <kbd>Alt</kbd> + <kbd>S</kbd> / <kbd>Alt</kbd> + <kbd>1</kbd>..`4` | `[Alt:S:Classic]` |
| Alternar vista Full ↔ Mini | <kbd>Alt</kbd> + <kbd>V</kbd> | `[Alt+V:Full]` |
| Statusline al cerrar (Box ↔ Minimal) | <kbd>Alt</kbd> + <kbd>L</kbd> | `[SL:Box]` |
| Recargar cuota en vivo | <kbd>Alt</kbd> + <kbd>R</kbd> | `↻` |
| Buscar actualizaciones ahora | <kbd>Alt</kbd> + <kbd>C</kbd> | `[Alt+C:Buscar]` |
| Instalar actualización detectada | <kbd>Alt</kbd> + <kbd>U</kbd> | Botón de actualización disponible |
| Audífonos 🎧 | <kbd>Alt</kbd> + <kbd>H</kbd> | `[♪Off]` / `[♪ON]` |
| Bailar / *poke* | <kbd>Alt</kbd> + <kbd>D</kbd> | 3 clics sobre la mascota |
| Modo Demo (recorre los 20 moods) | <kbd>Alt</kbd> + <kbd>M</kbd>, <kbd>←</kbd> / <kbd>→</kbd> | `[◀]` / `[▶]` |
| Salir limpiamente | <kbd>Alt</kbd> + <kbd>Q</kbd> / <kbd>Ctrl</kbd> + <kbd>C</kbd> | `[✕]` |

> [!TIP]
> Para seleccionar texto en Windows Terminal con el ratón activo, mantén presionado <kbd>Shift</kbd> mientras arrastras, o abre el panel con `--no-mouse`.

---

## 🔄 Actualizaciones y releases

CuotaAGY consulta releases estables en GitHub como máximo una vez cada 24 horas al ejecutar `agy`. La descarga **nunca inicia automáticamente**: siempre requiere un comando explícito o tu acción desde el panel.

| Comando | Descripción |
| :--- | :--- |
| `cuotaagy check` | Consulta GitHub respetando la caché de 24 horas. |
| `cuotaagy check --force` | Consulta GitHub al instante, ignorando la caché. |
| `agy-check-update` | Alias directo para comprobar actualizaciones ahora mismo. |
| `cuotaagy version` | Muestra la versión instalada y la última release conocida. |
| `cuotaagy update` | Comprueba y pide confirmación antes de actualizar. |
| `agy-update` | Acceso directo a la actualización (soporta `--yes` y `--force-check`). |

- El botón permanente **`Alt+C:Buscar`** en el panel consulta GitHub al instante; si hay una nueva versión, aparece **`Alt+U`** para instalarla.
- La versión instalada se muestra de forma continua en el pie del panel como `CuotaAGY vX.Y.Z`.
- Cada release incluye `Instalar-CuotaAGY.ps1`, un ZIP portable y `SHA256SUMS.txt`. El updater verifica el hash **SHA-256** antes de instalar y conserva tus preferencias, cuotas y cachés.

---

## 🧪 Pruebas rápidas

```powershell
$cli = "$env:USERPROFILE\.gemini\antigravity-cli"

# Recorrer los 20 moods en vivo:
node "$cli\panel.js" --demo

# Renderizar un solo frame en cualquier skin/vista:
node "$cli\panel.js" --once --full --skin classic
node "$cli\panel.js" --once --mini --skin cat

# Suite automatizada (desde el repositorio fuente):
node .\test\run-tests.js
```

---

## 📁 Estructura del proyecto

```text
CuotaAGY/
├── assets/
│   ├── logo.png                # Logotipo oficial de CuotaAGY
│   └── banner.png              # Banner principal para GitHub
├── Instalar-CuotaAGY.ps1       # Instalador todo-en-uno (auto-contenido)
├── statusline.js               # Statusline para agy (se simplifica a 1 línea con el panel abierto)
├── panel.js                    # Panel vivo TrueColor (~12 FPS)
├── panel.cmd                   # Lanzador directo de Windows con UTF-8
├── updater.js                  # Comprobador y actualizador seguro con verificación SHA-256
├── hotkey-daemon.ps1           # Listener silencioso Ctrl+Alt+P (Orca/Warp)
├── hotkey-helper.js            # Despachador del atajo para Orca/Warp
├── mascot/
│   ├── agypet-engine.js        # Motor procedural: 20 animaciones (classic/dark/gemini)
│   ├── cat-engine.js           # Motor de la skin Gato
│   ├── ansi-renderer.js        # Rasterizador TrueColor/ANSI-256 con medios bloques ▀/▄
│   ├── telemetry.js            # Parser incremental de transcript.jsonl + cuotas + Git
│   ├── mood-mapper.js          # Mapeo de estados/herramientas/cuotas → moods
│   └── prefs.js                # Preferencias compartidas + heartbeat atómico por sesión
└── test/                       # Fixtures JSON + suite de verificación
```

<details>
<summary><b>Archivos generados en tiempo de ejecución</b></summary>

En `%USERPROFILE%\.gemini\antigravity-cli\` se mantienen automáticamente:
- `cuotaagy-prefs.json` — preferencias del usuario.
- `quota-global.json` — caché global de cuota compartida en vivo.
- `sessions\cache-<id>.json` + `alive-<id>.json` — aislamiento por sesión con autolimpieza.
- `statusline-cache-<entorno>.json` + `panel-alive-<entorno>.json` — reenganche por entorno de terminal.

</details>

---

## 🔧 Solución de problemas

<details>
<summary><b>Warp no confirma el split</b></summary>

CuotaAGY configura la acción nativa `pane_group:add_horizontal` en
`$env:LOCALAPPDATA\warp\Warp\config\keybindings.yaml` con el atajo
`Ctrl+Alt+Shift+Right`. Si el panel no aparece en el split derecho, reabre Warp
para recargar los keybindings y vuelve a ejecutar `agy`.

Cuando el split no puede confirmarse por heartbeat, CuotaAGY muestra una pregunta
antes de abrir una ventana independiente. Puedes denegar el fallback y continuar
usando `agy` sin panel.

</details>

<details>
<summary><b>El panel se abre en ventana independiente en vez de split (Windows Terminal)</b></summary>

**Causa:** cuando Windows Terminal actúa como *terminal por defecto* de Windows 11
(*defterm*), el shell se adjunta a WT **después** de haberse lanzado, por lo que la
variable `WT_SESSION` nunca se inyecta
([microsoft/terminal#13006](https://github.com/microsoft/terminal/issues/13006)).
Si `$env:WT_SESSION` aparece vacío, ese es tu caso.

**Solución:** ya corregido en la versión actual del instalador: la detección no
depende de `WT_SESSION` y usa `wt -w 0 split-pane`, que engancha con la ventana
actual aunque la variable falte. Si tu perfil es antiguo, basta con re-ejecutar
el instalador.

**Verificación rápida:** en tu pestaña de WT, esto debe abrir un split de prueba
en la misma ventana:

```powershell
wt -w 0 split-pane -V -s 0.42 --title TEST cmd /k echo SPLIT-OK
```

</details>

<details>
<summary><b>Las funciones <code>agy</code> / <code>agy-panel</code> no existen</b></summary>

Tu sesión de PowerShell no cargó el perfil: ejecuta `. $PROFILE` o abre una
pestaña nueva. Si usas PowerShell 7 (`pwsh`), verifica que
`~\Documents\PowerShell\Microsoft.PowerShell_profile.ps1` exista (el instalador
lo crea si detecta `pwsh`).

</details>

<details>
<summary><b>El panel no reengancha a mi sesión de <code>agy</code></b></summary>

`agy-panel` se reengancha por **directorio + entorno de terminal**. Asegúrate de
abrirlo en la misma carpeta del proyecto y el mismo tipo de terminal donde corre
tu sesión de `agy`. Con varias sesiones simultáneas, cada panel muestra
exclusivamente la suya.

</details>

---

## 🙏 Créditos y licencia

- El diseño pixel-art de la mascota, sus máscaras, degradados y animaciones provienen de **[AgyPet](https://github.com/yvs1n/agypet)** por **Yassin Ragab**, publicado bajo licencia **MIT**.
- CuotaAGY es un proyecto independiente y no está afiliado a Google, Gemini ni Antigravity.
- Distribuido bajo licencia **[MIT](LICENSE)** — © 2026 Josafat Murillo.

<div align="center">
  <br/>
  <a href="#cuotaagy">⬆ Volver arriba</a>
</div>

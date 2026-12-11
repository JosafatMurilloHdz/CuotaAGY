<div align="center">

# 🌈 CuotaAGY

**Statusline + panel vivo TrueColor con mascota procedural para Antigravity CLI (`agy`)**

Tu asistente `agy` con personalidad propia: cuotas Gemini en vivo, telemetría completa
y una mascota pixel-art que reacciona a cada herramienta, error y celebración.

![Versión](https://img.shields.io/badge/versi%C3%B3n-4.0-A155F4?style=flat-square)
![Licencia](https://img.shields.io/badge/licencia-MIT-3FC1C3?style=flat-square)
![Plataforma](https://img.shields.io/badge/plataforma-Windows-0078D4?style=flat-square)
![Node](https://img.shields.io/badge/node-%E2%89%A518-339933?style=flat-square)
![Terminal](https://img.shields.io/badge/terminal-WT%20%C2%B7%20Orca%20%C2%B7%20Zed%20%C2%B7%20VSCode%20%C2%B7%20Warp-8B5CF6?style=flat-square)

<!-- 📸 Coloca aquí tu GIF de demostración (docs/demo.gif) -->
<!-- ![Demo de CuotaAGY](docs/demo.gif) -->

*Demo: panel vivo con skin `classic`, cuotas 5h/7d en tiempo real y AgyPet celebrando un `Done` con confeti.*

</div>

---

## ✨ ¿Qué es?

**CuotaAGY** añade a [Antigravity CLI](https://antigravity.google) (`agy`) dos cosas que no sabías que necesitabas:

1. **Un statusline informativo** — proyecto, rama Git, modelo, costo, contexto y cuota, siempre visible.
2. **Un panel vivo TrueColor a ~12 FPS** en un split lateral, con la mascota procedural **AgyPet** que cambia de humor según lo que hace tu agente: duerme si está inactivo, suda si la cuota está baja, celebra con confeti al terminar, se pone audífonos si se lo pides.

Las cuotas (`5h` y `7d`) se sincronizan **en vivo entre todas tus terminales y paneles abiertos**, incluso de proyectos distintos.

## 🎭 Características

| | |
|---|---|
| 🐾 **Mascota AgyPet** | 20 moods reales mapeados a actividad de `agy`: `Sleeping`, `Working`, `Error`, `Thinking`, `Done` (¡con confeti!), `Delegating`, y más |
| 🎨 **4 skins intercambiables en vivo** | `classic` (arco de Google), `dark` (grafito), `gemini` (estrella multicolor), `cat` (gato con audífonos) |
| 📊 **Cuotas en vivo** | Gauges `5h`/`7d` con cuenta regresiva, sincronizados entre todos tus paneles vía caché global |
| 🧵 **Multi-sesión aislada** | Varios proyectos/hilos simultáneos sin mezclarse; cada panel muestra exclusivamente su sesión |
| 🖱️ **Interactivo** | Clics de ratón (SGR) + atajos de teclado para todo: skin, vista, recargar cuota, bailar, modo demo |
| 🪟 **Split automático** | Al ejecutar `agy`, el panel se abre solo como split derecho (Windows Terminal, Orca y Warp) y **se cierra solo** al salir |
| ⚡ **Bajo consumo** | Lectura incremental de `transcript.jsonl`, *Synchronized Output* sin parpadeo y ~3.5 FPS en reposo |
| 🧠 **Telemetría completa** | Rama, `cycle_mode`, modelo + `effort`, costo y subagentes, contexto, hit de caché, `⚠compact`, sandbox, `vim`, tareas y artefactos |

## ⚙️ Requisitos

- **Windows** con **Node.js 18+** en el `PATH`.
- **Antigravity CLI (`agy`)**.
- Opcional (recomendado): **Windows Terminal**, **Orca** o **Warp** para el split automático. También funciona en Zed, VS Code, Cursor y Windsurf.

## 🚀 Instalación (1 comando)

Descarga [`Instalar-CuotaAGY.ps1`](Instalar-CuotaAGY.ps1) y desde PowerShell, en la carpeta donde lo guardaste:

```powershell
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1
```

El instalador hace todo de forma automática y segura:

1. Extrae los scripts en `%USERPROFILE%\.gemini\antigravity-cli\` (con respaldo si ya había un `statusline.js` distinto).
2. Registra el bloque `statusLine` en el `settings.json` de Antigravity CLI.
3. Agrega las funciones `agy`, `agy-panel`, `agy-skin` y `agy-sl` a tu perfil de PowerShell.
4. Registra el atajo **`Ctrl+Alt+P`** en Windows Terminal, VS Code, Cursor, Windsurf, Zed, Warp y Alacritty (con respaldo `.cuotaagy.bak` de cada archivo modificado).

Después cierra y reabre tu terminal (o ejecuta `. $PROFILE`) y corre `agy`.

```powershell
# Opciones del instalador
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -NoProfile          # no tocar $PROFILE
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -NoTerminalShortcut # sin Ctrl+Alt+P
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -NoHotkeyDaemon     # sin listener global de teclado
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -InstallDir "C:\ruta"

# Desinstalación completa y limpia
powershell -ExecutionPolicy Bypass -File .\Instalar-CuotaAGY.ps1 -Uninstall
```

## 🕹️ Uso

| Comando | Qué hace |
|---|---|
| `agy` | Abre `agy` + su panel grande **automático en split derecho** (WT/Orca/Warp). Si el split no puede confirmarse, pregunta antes de usar una ventana dedicada. Se cierra solo al salir |
| `agy --no-panel` | Abre `agy` sin panel automático |
| `agy-panel` | Abre el panel manualmente en cualquier terminal/split; se **reengancha** a la sesión de `agy` activa en ese directorio (acepta `--full`, `--mini`, `--demo`, `--skin ...`) |
| `agy-skin classic\|dark\|gemini\|cat` | Cambia la skin desde la terminal |
| `agy-sl box\|minimal` | Elige el statusline cuando el panel está cerrado (`box` = recuadro con mini-mascota; `minimal` = 2 líneas) |
| `Ctrl+Alt+P` | Abre/reabre el panel grande desde casi cualquier terminal |

Los subcomandos no interactivos (`agy usage`, `agy models`, `agy mcp ...`, `agy -p "..."`) pasan directo a `agy` sin abrir nada.

## 🔄 Actualizaciones y releases

CuotaAGY detecta releases estables en GitHub como máximo una vez cada 24 horas cuando se ejecuta `agy`.
La descarga no comienza automáticamente: siempre requiere un comando explícito o una acción del panel.

| Comando | Qué hace |
|---|---|
| `cuotaagy check` | Consulta GitHub usando la caché reciente cuando corresponde |
| `cuotaagy check --force` | Consulta GitHub ahora mismo, ignorando la caché de 24 horas |
| `agy-check-update` | Alias directo para consultar GitHub ahora mismo |
| `cuotaagy version` | Muestra la versión instalada y la última release conocida |
| `cuotaagy update` | Comprueba y pide confirmación antes de actualizar |
| `agy-update` | Acceso directo a la actualización |
| `agy-update --yes` | Actualiza sin la pregunta interactiva |
| `agy-update --force-check` | Ignora la caché de 24 horas |

El botón permanente `Alt+C:Buscar` consulta GitHub al instante. Si encuentra una release,
aparece el botón `Alt+U` para instalarla; la búsqueda nunca instala automáticamente.
La versión instalada se muestra continuamente en el pie del panel como `CuotaAGY vX.Y.Z`.

Cada release publica `Instalar-CuotaAGY.ps1`, un ZIP portable y `SHA256SUMS.txt`.
El updater verifica el hash antes de ejecutar el instalador y conserva preferencias, cuotas y cachés.

### Atajos del panel

| Acción | Teclado | Clic |
|---|---|---|
| Rotar skin (Classic → Dark → Gemini → Gato) | `Alt+S` / `Alt+1..4` | Botón `[Alt:S:Classic]` |
| Alternar vista Full ↔ Mini | `Alt+V` | Botón `[Alt+V:Full]` |
| Statusline al cerrar (Box ↔ Minimal) | `Alt+L` | Botón `[SL:Box]` |
| Recargar cuota en vivo | `Alt+R` | `↻` |
| Buscar actualizaciones ahora | `Alt+C` | `[Alt+C:Buscar]` |
| Instalar actualización detectada | `Alt+U` | Botón de actualización disponible |
| Audífonos 🎧 | `Alt+H` | `[♪Off]` / `[♪ON]` |
| Bailar / *poke* | `Alt+D` | 3 clics sobre la mascota |
| Modo Demo (recorre los 20 moods) | `Alt+M`, `←`/`→` | Botón `[◀]` / `[▶]` |
| Salir limpiamente | `Alt+Q` / `Ctrl+C` | Botón `[✕]` |

> 💡 Para seleccionar texto en Windows Terminal con el ratón activo, mantén `Shift` mientras arrastras, o abre el panel con `--no-mouse`.

## 🧪 Pruebas rápidas

```powershell
$cli = "$env:USERPROFILE\.gemini\antigravity-cli"

# Recorre los 20 moods en vivo:
node "$cli\panel.js" --demo

# Un solo frame en cualquier skin/vista:
node "$cli\panel.js" --once --full --skin classic
node "$cli\panel.js" --once --mini --skin cat

# Suite automatizada (desde el repo fuente):
node .\test\run-tests.js
```

## 📁 Estructura

```
CuotaAGY/
├── Instalar-CuotaAGY.ps1     # Instalador todo-en-uno (auto-contenido)
├── statusline.js             # Statusline que ejecuta agy (se simplifica a 1 línea con el panel abierto)
├── panel.js                   # Panel vivo TrueColor (~12 FPS)
├── panel.cmd                  # Lanzador directo de Windows con UTF-8
├── hotkey-daemon.ps1          # Listener silencioso Ctrl+Alt+P (Orca/Warp)
├── hotkey-helper.js           # Despachador del atajo para Orca/Warp
├── mascot/
│   ├── agypet-engine.js       # Motor procedural: 20 animaciones (classic/dark/gemini)
│   ├── cat-engine.js          # Motor de la skin Gato
│   ├── ansi-renderer.js       # Rasterizador TrueColor/ANSI-256 con medios bloques ▀/▄
│   ├── telemetry.js           # Parser incremental de transcript.jsonl + cuotas + Git
│   ├── mood-mapper.js         # Mapeo de estados/herramientas/cuotas → moods
│   └── prefs.js               # Preferencias compartidas + heartbeat atómico por sesión
└── test/                      # Fixtures JSON + suite de verificación
```

En tiempo de ejecución se generan en `%USERPROFILE%\.gemini\antigravity-cli\`:
`cuotaagy-prefs.json` (preferencias), `quota-global.json` (cuota compartida en vivo),
`sessions\cache-<id>.json` + `alive-<id>.json` (aislamiento por sesión, autoclean),
`statusline-cache-<entorno>.json` + `panel-alive-<entorno>.json` (reenganche por entorno).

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
(defterm), el shell se adjunta a WT **después** de haberse lanzado, por lo que la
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
pestaña nueva. Si usas pwsh 7, verifica que
`~\Documents\PowerShell\Microsoft.PowerShell_profile.ps1` exista (el instalador
lo crea si detecta pwsh).
</details>

<details>
<summary><b>El panel no reengancha a mi sesión de <code>agy</code></b></summary>

`agy-panel` se reengancha por **directorio + entorno de terminal**. Asegúrate de
abrirlo en la misma carpeta del proyecto y el mismo tipo de terminal donde corre
tu sesión de `agy`. Con varias sesiones simultáneas, cada panel muestra
exclusivamente la suya.
</details>

## 🙏 Créditos

- El diseño pixel-art de la mascota, sus máscaras, degradados y animaciones provienen de
  **[AgyPet](https://github.com/yvs1n/agypet)** por **Yassin Ragab**, publicado bajo licencia **MIT**.
- CuotaAGY es un proyecto independiente y no está afiliado a Google, Gemini ni Antigravity.

## 📄 Licencia

Distribuido bajo licencia [MIT](LICENSE) — © 2026 Josafat Murillo.

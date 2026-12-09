# HOOD Malevolence (HM)

## Español

HOOD Malevolence (**HM.exe**) es HOOD solo para servidores, como FiveM. Al abrirlo sale la pantalla de HM en lugar
del menú de HOOD: lista de servidores (red local, lista pública, un directorio, favoritos y recientes), buscador,
IP:puerto, **CONECTAR**, **AJUSTES** (la ventana del juego) y **SALIR**. Al salir del servidor vuelves a
esa pantalla, con el motivo si se cortó.

**Mods de los servidores:** al conectar, HM pregunta al servidor qué mods usa (TCP puerto + 1). Si hay que descargar o
encender alguno, te pregunta antes, cada vez (avisa si los mods llevan código). Luego los descarga a
`%APPDATA%\HOOD_Malevolence\mods\<id del mod>`, comprueba cada archivo (SHA-256), los enciende, apaga los mods de juego
que ese servidor no usa y entra. Si algún mod necesita reiniciar el juego, HM se reinicia solo y vuelve a conectar
(`hm/hm_server_mods.gd`). Todo lo que manda el servidor se trata como no fiable: nombres y rutas se comprueban y hay
límite de tamaño. La descarga va por HTTP sin cifrar: solo acepta mods de servidores en los que confíes.

**Panel de admin (F9):** dentro de un HOOD Dedicated Server, si eres admin, F9 abre el panel de comandos
(`hm/hm_admin.gd`). Ser admin pide una llave secreta que el servidor le da a tu HM cuando el dueño escribe
`setgroup` contigo dentro; HM la guarda por servidor. Sin la llave, poner el nombre de cuenta de otro no sirve.

**Necesita HOOD comprado e instalado en Steam:** HM no trae archivos del juego. Al arrancar busca HOOD en tus
bibliotecas de Steam (el manifiesto de la app 5165390; una carpeta copiada a mano no cuenta) y comprueba que Steam
está abierto con una cuenta que tiene HOOD. Si no, avisa y se cierra.

**Siempre DirectX 12**, sin la intro de HOOD y sin reiniciarse para cambiar de sistema gráfico.

**Instalar:** descarga `HM_Setup.exe` (en Releases) y ábrelo. Busca HOOD en Steam, crea la carpeta `HOOD Malevolence`
junto a la de HOOD y el acceso directo **HOOD Malevolence** en el escritorio. Para reparar, ábrelo otra vez.
Opciones: `--game "ruta\a\HOOD"`, `--quiet` (sin ventanas). Windows puede avisar la primera vez porque el exe no está
firmado: "Más información" → "Ejecutar de todas formas".

**Compilar el instalador:** `setup\build.cmd` (solo necesita Windows: usa el compilador de C# que trae .NET Framework).
Deja `dist\HM_Setup.exe`, con el código de `hm\` y `override.cfg` dentro (`setup\HMSetup.cs`).

**Cómo está hecho:**
- `HM.exe` es una copia de tu `HOOD.exe` con el icono de HM; `HM.pck` es un enlace duro a tu `HOOD.pck` (el mismo
  archivo con otro nombre, sin ocupar más). Los hace el instalador, que se queda como `hm\hm_setup.exe`: si Steam
  actualiza HOOD, HM lo nota al abrirse, se cierra, `hm_setup.exe --relink` los rehace y HM se vuelve a abrir solo.
- Al arrancar no sale el "made by AOZ" de HOOD: sale la intro de HM (`hm/hm_intro.gd`): el logo de HOOD Malevolence y
  después los créditos: HOOD es un juego de AOZ, todos los créditos a AOZ, HM es solo un launcher para servidores
  dedicados. Los logos están en `hm/` (`logo.png`, `wordmark.png`, `hm.ico`); los originales y la herramienta que
  los preparó, en `art/`.
- El código de HM está en `hm\` (`hm.gd`: Steam, DirectX 12, enlaces; `hm_ui.gd`: la pantalla). Lo carga el
  `override.cfg` de HM al arrancar, como un script más del juego: es parte de HM, no un mod (no sale en MODS ni se
  puede apagar). La carpeta `mods\` de HM queda para mods de verdad, con el cargador oficial del juego.
- `override.cfg`: nombre, carpeta de datos propia y DirectX 12 por defecto.
- Partidas, ajustes y mods activados van en `%APPDATA%\HOOD_Malevolence`. La primera vez copia los ajustes de tu HOOD,
  nunca las partidas. Tu HOOD normal no se toca.

## English

HOOD Malevolence (**HM.exe**) is HOOD only for servers, like FiveM. It opens on HM's own screen instead of HOOD's
main menu: server list (this network, the public list, a directory, favorites and recent), search, IP:port,
**CONNECT**, **SETTINGS** (the game's own window) and **QUIT**. Leaving a server brings you back to that
screen, with the reason when the connection dropped.

**Server mods:** on connect, HM asks the server which mods it runs (TCP port + 1). Whenever some must be downloaded or
turned on, it asks you first, every time (with a warning when the mods run code). Then it downloads them into
`%APPDATA%\HOOD_Malevolence\mods\<mod id>`, checks every file (SHA-256), turns them on, turns off gameplay mods that
server doesn't run and joins. When a mod needs a game restart, HM restarts by itself and connects again
(`hm/hm_server_mods.gd`). Everything a server sends is untrusted: names and paths are checked, sizes capped. The
download is plain HTTP: only accept mods from servers you trust.

**Admin panel (F9):** on a HOOD Dedicated Server, admins open the command panel with F9 (`hm/hm_admin.gd`). Being an
admin takes a secret key the server gives your HM when the owner runs `setgroup` while you play; HM keeps it per
server. Without the key, typing someone else's account name gets nobody in.

**It needs HOOD bought and installed on Steam:** HM ships no game file. At start it finds HOOD in your Steam libraries
(app 5165390's manifest; a folder copied by hand does not count) and checks Steam is running on an account that owns
HOOD. If not, it says so and closes.

**Always DirectX 12**, without HOOD's intro and without restarting onto another graphics API.

**Install:** download `HM_Setup.exe` (from Releases) and open it. It finds HOOD through Steam, makes a
`HOOD Malevolence` folder next to HOOD's and a **HOOD Malevolence** desktop shortcut. To repair, open it again.
Options: `--game "path\to\HOOD"`, `--quiet` (no windows). Windows may warn the first time because the exe is not
signed: "More info" → "Run anyway".

**Build the setup:** `setup\build.cmd` (needs only Windows: the C# compiler that comes with .NET Framework). It makes
`dist\HM_Setup.exe`, with `hm\` and `override.cfg` inside (`setup\HMSetup.cs`).

**How it is made:**
- `HM.exe` is a copy of your `HOOD.exe` with HM's icon; `HM.pck` is a hard link to your `HOOD.pck` (the same file
  under another name, no extra space). The setup makes them and stays as `hm\hm_setup.exe`: after a Steam update HM
  notices at start, closes, `hm_setup.exe --relink` makes them again and HM starts over by itself.
- HOOD's "made by AOZ" card never plays: HM's own does (`hm/hm_intro.gd`): the HOOD Malevolence logo, then the
  credit: HOOD is a game by AOZ, all credit to AOZ, HM is only a launcher for dedicated servers. The logos are in
  `hm/` (`logo.png`, `wordmark.png`, `hm.ico`); the originals and the tool that made them, in `art/`.
- HM's code is in `hm\` (`hm.gd`: Steam, DirectX 12, links; `hm_ui.gd`: the screen). HM's `override.cfg` loads it
  at start like any game script: it is part of HM, not a mod (not in MODS, can't be turned off). HM's `mods\` folder
  is for real mods, with the game's own mod loader.
- `override.cfg`: the name, its own data folder and DirectX 12 as the default.
- Saves, settings and mod choices live in `%APPDATA%\HOOD_Malevolence`. The first time it copies your HOOD's settings,
  never its saves. Your normal HOOD is not touched.

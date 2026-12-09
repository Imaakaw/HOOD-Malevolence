extends Node
## HOOD Malevolence (HM): HM.exe is HOOD only for servers, like FiveM. This is HM's own code (an autoload from the
## HM folder's override.cfg, after the game's own autoloads; not a mod: it can't be turned off):
## - HOOD must be installed through Steam (its app manifest in a Steam library), Steam running and the account
##   owning HOOD; else a message and HM closes;
## - HM.pck and Steam's DLLs are hard links to the Steam copy's files; HM.exe is a copy of HOOD.exe with HM's icon
##   (make_exe.ps1, which notes the HOOD.exe it was made from in exe_source.txt). After a Steam update HM makes them
##   again and starts over by itself;
## - DirectX 12 always;
## - HOOD's "made by AOZ" card never plays: HM's own (hm_intro.gd: HM's logo, then the credit to AOZ) does;
## - its own screen (hm_ui.gd) instead of HOOD's main menu: servers, settings, mods, quit. Joining stays in this
##   process; leaving the server brings the screen back.
## Outside the HOOD Malevolence folder (no hood/malevolence setting) it does nothing.

const APP_ID := 5165390
const LOGO := "res://hm/logo.png"
const EXE_SOURCE := "res://hm/exe_source.txt"

var _es := TranslationServer.get_locale().begins_with("es")


func _t(es: String, en: String) -> String:
	return es if _es else en


func _ready() -> void:
	if not bool(ProjectSettings.get_setting("hood/malevolence", false)):
		return
	# HOOD's studio card ("made by AOZ"): HM shows its own, with the credit to AOZ
	get_tree().node_added.connect(func(n: Node) -> void:
		if n.name == &"BootIntro" and n.has_method(&"skip"):
			n.call_deferred(&"skip", true))
	DisplayServer.set_icon(Image.load_from_file(LOGO))
	_title.call_deferred()
	var game := _find_hood()
	if game == "":
		_close(_t("HOOD Malevolence necesita HOOD comprado e instalado en Steam.",
			"HOOD Malevolence needs HOOD bought and installed on Steam."))
		OS.shell_open("steam://store/%d" % APP_ID)
		return
	if not Net.steam_available() or not Steam.isSubscribed():
		_close(_t("Steam tiene que estar abierto, con una cuenta que tenga HOOD.",
			"Steam must be running, signed in to an account that owns HOOD."))
		return
	if _outdated(game):
		_relink_and_restart(game)
		return
	if GameConfig.render_driver != "d3d12":
		GameConfig.render_driver = "d3d12"
		GameConfig.save_settings()
	# HOOD's crash guard: a start that never reached the menu (HM closed hard) leaves this note, and the next start
	# switches to the other graphics API (Vulkan). HM is DirectX 12 always, so the note goes.
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://graphics_boot.txt"))
	add_child(preload("hm_ui.gd").new())
	# the F9 admin panel sits where HOOD Dedicated Server's admin node is, so their RPCs meet
	var holder := Node.new()
	holder.name = "HoodServer"
	holder.add_child(preload("hm_admin.gd").new())
	get_tree().root.add_child.call_deferred(holder)
	var intro: CanvasLayer = preload("hm_intro.gd").new()
	add_child(intro)
	print("[HM] HOOD Malevolence ready (HOOD from Steam: %s)" % game)
	if OS.get_cmdline_user_args().has("--hm-shot"):   # tests: the two intro cards
		await get_tree().create_timer(1.4).timeout
		get_viewport().get_texture().get_image().save_png("user://hm_shot_intro_logo.png")
		await get_tree().create_timer(2.3).timeout
		get_viewport().get_texture().get_image().save_png("user://hm_shot_intro_credit.png")


## HOOD's runtime is a debug build, which writes " (DEBUG)" after the window's title: the title again, after it.
func _title() -> void:
	for i in 2:
		await get_tree().create_timer(0.5).timeout
		DisplayServer.window_set_title("HOOD Malevolence")


## The player's HOOD as Steam installed it: Steam's libraries (libraryfolders.vdf) and app 5165390's manifest.
## A folder copied by hand has no manifest, so it does not count.
func _find_hood() -> String:
	var steam := _reg("HKCU\\Software\\Valve\\Steam", "SteamPath").replace("\\", "/")
	if steam == "":
		return ""
	var libs: Array = [steam]
	var vdf := steam.path_join("steamapps/libraryfolders.vdf")
	if FileAccess.file_exists(vdf):
		for m in RegEx.create_from_string("\"path\"\\s+\"([^\"]+)\"").search_all(FileAccess.get_file_as_string(vdf)):
			libs.append(m.get_string(1).replace("\\\\", "/").replace("\\", "/"))
	for lib: String in libs:
		var manifest := lib.path_join("steamapps/appmanifest_%d.acf" % APP_ID)
		if not FileAccess.file_exists(manifest):
			continue
		var m := RegEx.create_from_string("\"installdir\"\\s+\"([^\"]+)\"").search(FileAccess.get_file_as_string(manifest))
		if m == null:
			continue
		var dir := lib.path_join("steamapps/common").path_join(m.get_string(1))
		if FileAccess.file_exists(dir.path_join("HOOD.exe")) and FileAccess.file_exists(dir.path_join("HOOD.pck")):
			return dir
	return ""


func _reg(key: String, value: String) -> String:
	var out := []
	if OS.execute("reg", ["query", key, "/v", value], out) != 0 or out.is_empty():
		return ""
	for line in String(out[0]).split("\n"):
		if line.contains(value) and line.contains("REG_SZ"):
			return line.get_slice("REG_SZ", 1).strip_edges()
	return ""


## The files HM links to the Steam copy (HM.exe is made by make_exe.ps1 instead).
func _links(game: String) -> Dictionary:
	var pairs := {"HOOD.pck": "HM.pck", "steam_appid.txt": "steam_appid.txt"}
	for f in DirAccess.get_files_at(game):
		if f.get_extension().to_lower() == "dll":
			pairs[f] = f
	return pairs


## A Steam update writes a new HOOD.exe / HOOD.pck: HM's links and copy still hold the old ones.
func _outdated(game: String) -> bool:
	var pck := game.path_join("HOOD.pck")
	var mine := OS.get_executable_path().get_base_dir().path_join("HM.pck")
	if FileAccess.get_modified_time(pck) != FileAccess.get_modified_time(mine) or _size(pck) != _size(mine):
		return true
	var exe := game.path_join("HOOD.exe")
	var made_from := FileAccess.get_file_as_string(EXE_SOURCE).strip_edges() if FileAccess.file_exists(EXE_SOURCE) else ""
	return made_from != "%d|%d" % [FileAccess.get_modified_time(exe), _size(exe)]


static func _size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else -1


## HM is running from the files it has to replace: a small script waits for HM to close, makes HM.exe again (with
## HM's icon) and links the rest again, then starts HM once more.
func _relink_and_restart(game: String) -> void:
	var here := OS.get_executable_path().get_base_dir().replace("/", "\\")
	var steam_dir := game.replace("/", "\\")
	var lines := PackedStringArray(["@echo off", "timeout /t 2 /nobreak >nul",
		"powershell -NoProfile -ExecutionPolicy Bypass -File \"%s\\hm\\make_exe.ps1\" -GameDir \"%s\"" % [here, steam_dir]])
	var pairs := _links(game)
	for name: String in pairs:
		var to := "%s\\%s" % [here, pairs[name]]
		var from := "%s\\%s" % [steam_dir, name]
		lines.append("del /f \"%s\" >nul 2>nul" % to)
		lines.append("mklink /H \"%s\" \"%s\" >nul || copy /y \"%s\" \"%s\" >nul" % [to, from, from, to])
	lines.append("start \"\" \"%s\\HM.exe\" --rendering-driver d3d12 -- --no-intro" % here)
	var script := OS.get_user_data_dir().path_join("hm_update.cmd")
	var f := FileAccess.open(script, FileAccess.WRITE)
	f.store_string("\r\n".join(lines) + "\r\n")
	f.close()
	OS.create_process("cmd", ["/c", script.replace("/", "\\")])
	get_tree().quit()


func _close(message: String) -> void:
	OS.alert(message, "HOOD Malevolence")
	get_tree().quit()

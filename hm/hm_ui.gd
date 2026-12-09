extends CanvasLayer
## HOOD Malevolence's own screen, over HOOD's title screen (blurred behind glass panels): a top bar (HOME, SERVERS,
## SETTINGS, the player, quit; no MODS: a server's mods come with joining it), HOME (welcome, play the last server, favorites and recent as cards) and
## SERVERS (ALL / FAVORITES / HISTORY, search or IP:port, the list, and the picked server's panel with CONNECT).
## Joining is the game's own (Net.join_game, as PLAY > JOIN BY IP). The screen hides while joining and playing and
## comes back, with the reason, when the session ends or the connection fails. Started by hm.gd.

const LAN_PORT := 27099          # dedicated servers announce themselves here every 2 s
const LAN_FORGET_MS := 8000
const DEFAULT_PORT := 27015
const OFFICIAL_LIST := "https://raw.githubusercontent.com/Imaakaw/HOOD-Mod-Loader/main/api/servers"
const FAV_FILE := "user://hm_favorites.json"
const RECENT_FILE := "user://hm_recent.json"
const DIRECTORY_FILE := "user://hm_directory.txt"
const TRUST_FILE := "user://hm_trusted_servers.json"   # "address:port" of servers whose mods the player accepted
const RECENT_MAX := 12

const C_TINT := Color(0.035, 0.02, 0.055, 0.6)
## Windows' icon font (Segoe MDL2 Assets): power, refresh, settings, search, star outline, star
const ICON_POWER := ""
const ICON_REFRESH := ""
const ICON_GEAR := ""
const ICON_STAR := ""
const ICON_STAR_ON := ""
const C_BAR := Color(0.035, 0.035, 0.05, 0.92)
const C_GLASS := Color(0.07, 0.07, 0.095, 0.86)
const C_GLASS2 := Color(0.11, 0.11, 0.145, 0.9)
const C_FIELD := Color(1, 1, 1, 0.06)
const C_HOVER := Color(1, 1, 1, 0.05)
const C_LINE := Color(1, 1, 1, 0.07)
const C_ACCENT := Color(0.6, 0.2, 0.88)       # HM's purple (the logos)
const C_ACCENT_HI := Color(0.75, 0.36, 1.0)
const C_TEXT := Color(0.95, 0.95, 0.97)
const C_DIM := Color(0.66, 0.66, 0.72)
const C_MUTED := Color(0.44, 0.44, 0.5)
const C_OK := Color(0.4, 0.86, 0.5)
const C_BAD := Color(1.0, 0.45, 0.42)

const BLUR_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec4 tint : source_color;
void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, 4.0).rgb;
	float v = 1.0 - smoothstep(0.35, 1.25, length(SCREEN_UV - vec2(0.5)));
	COLOR = vec4(mix(c, tint.rgb, tint.a) * mix(0.55, 1.0, v), 1.0);
}
"""

var _es := TranslationServer.get_locale().begins_with("es")
var _page := 0          # 0 home, 1 servers
var _tab := 0           # servers: 0 all, 1 favorites, 2 history
var _lan := {}
var _lan_in := PacketPeerUDP.new()
var _lan_tried := false
var _public: Array = []
var _official: Array = []
var _selected := {}
var _away := ""         # a game window open over the screen (settings, mods): back when it closes
var _away_since := 0
var _away_seen := false  # that window was seen open (it may open a moment later, after the menu is back)
var _server_mods: Node     # hm_server_mods.gd: a server's own mods before joining it
var _preparing := false
var _dialog: Control
var _dialog_title: Label
var _dialog_text: Label
var _dialog_yes: Button
signal _answered(yes: bool)
var _http: HTTPRequest
var _http_official: HTTPRequest
var _font: SystemFont
var _font_bold: SystemFont
var _icons: SystemFont
var _main_menu: CanvasItem   # HOOD's own title menu: never shown in HM (it has PLAY)
var _avatar: PanelContainer
var _avatar_letter: Label
var _name_label: Label
var _shown_name := ""

var _root: Control
var _nav: Array[Button] = []
var _nav_lines: Array[ColorRect] = []
var _pages: Array[Control] = []
var _home: VBoxContainer
var _tabs: Array[Button] = []
var _search: LineEdit
var _list: VBoxContainer
var _count: Label
var _url_row: HBoxContainer
var _url_edit: LineEdit
var _detail: VBoxContainer
var _toast: Label


func _init() -> void:
	layer = 90


func _t(es: String, en: String) -> String:
	return es if _es else en


func _ready() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Segoe UI", "Helvetica Neue", "Arial"])
	_font_bold = SystemFont.new()
	_font_bold.font_names = _font.font_names
	_font_bold.font_weight = 700
	_icons = SystemFont.new()
	_icons.font_names = PackedStringArray(["Segoe MDL2 Assets", "Segoe Fluent Icons"])
	_build()
	get_tree().node_added.connect(func(n: Node) -> void:
		if n.name == &"MainMenu" and n is CanvasItem:
			_main_menu = n
			_main_menu.visible = false)
	_http = HTTPRequest.new()
	_http.timeout = 15.0
	add_child(_http)
	_http.request_completed.connect(_on_directory)
	_http_official = HTTPRequest.new()
	_http_official.timeout = 15.0
	add_child(_http_official)
	_http_official.request_completed.connect(func(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		var parsed = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
		if parsed is Dictionary and parsed.get("servers") is Array:
			_official = (parsed["servers"] as Array).slice(0, 200)
			_refill())
	_refresh()
	var poll := Timer.new()
	poll.wait_time = 0.5
	poll.autostart = true
	add_child(poll)
	poll.timeout.connect(_tick)
	Net.join_started.connect(func() -> void: _show(false))
	Net.session_started.connect(func() -> void: _show(false))
	Net.connection_failed.connect(func(reason: String) -> void:
		_show(true)
		_say(_t("No se pudo conectar: %s", "Could not connect: %s") % reason, true))
	Net.session_ended.connect(func(reason: String) -> void:
		await get_tree().create_timer(0.6).timeout   # a refusal over mods opens the game's NEEDS MODS window first
		if _away != "":
			return
		_show(true)
		_say(_t("Saliste del servidor.", "You left the server.") if reason == "Left the session"
			else _t("Se cerró la conexión con el servidor: %s", "The server connection closed: %s") % reason,
			reason != "Left the session"))
	# a refusal over mods: the game's NEEDS MODS window gets them and joins again
	Net.mods_needed.connect(func(_join: Dictionary, diff: Dictionary) -> void:
		print("[HM] the server needs other mods: ", JSON.stringify(diff))
		_away_to(&"menu_mods", false)
		if OS.get_cmdline_user_args().has("--hm-needs-shot"):   # tests: a picture of the game's NEEDS MODS window
			await get_tree().create_timer(4.0).timeout
			get_viewport().get_texture().get_image().save_png("user://hm_shot_needs.png"))
	# "HM.exe -- --hm-connect=IP:port": straight into that server, as CONNECT (a shortcut per server, tests)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hm-connect="):
			_join_typed.call_deferred(arg.substr(13))
	if OS.get_cmdline_user_args().has("--hm-shot"):   # tests: pictures of both pages in user://, then quit
		await get_tree().create_timer(10.0).timeout
		_go(0)
		await get_tree().create_timer(0.6).timeout
		get_viewport().get_texture().get_image().save_png("user://hm_shot_home.png")
		var never := Time.get_ticks_msec() + 3600000   # in memory only, never saved
		_lan["shot:1"] = {"name": "Malevolence RP | Ciudad", "motd": "Economía, trabajos y bandas · Discord en el MOTD",
			"address": "127.0.0.1", "port": 27015, "players": 27, "max_players": 64, "game_version": "0.14.38",
			"mods": "reshape_arms@2.1.0,reshape_inventory@1.1.1,rp_core@0.3.0", "mods_ws": "3852596785,3852596519,0",
			"lan": true, "seen": never}
		_lan["shot:2"] = {"name": "Brookhatten Freeroam", "motd": "Sin mods · entra y juega", "address": "127.0.0.1",
			"port": 27016, "players": 4, "max_players": 20, "game_version": "0.14.38", "mods": "", "mods_ws": "",
			"lan": true, "seen": never}
		_go(1)
		var rows := _rows()
		if not rows.is_empty():
			_selected = rows[0]
			_refill()
		await get_tree().create_timer(0.6).timeout
		get_viewport().get_texture().get_image().save_png("user://hm_shot_servers.png")
		get_tree().quit()


func _show(on: bool) -> void:
	visible = on and not Net.is_online()
	if visible:
		_refill()


## SETTINGS, or the NEEDS MODS card a server opens: the game's window over the title screen, then this screen again once it closes.
func _away_to(window: StringName, open: bool) -> void:
	_away = String(window)
	_away_since = Time.get_ticks_msec()
	_away_seen = false
	visible = false
	if open:
		UIManager.open(window)


## The player's Steam name (like FiveM); the game's saved name only when Steam gives none.
func _player_name() -> String:
	var persona := Net.steam_persona().strip_edges()
	if persona != "":
		return persona.substr(0, 24)
	var saved := String(GameConfig.player_name).strip_edges()
	return saved if saved != "" else "Tenant"


## The top bar's player: Steam may give the name a moment after start, so it is checked again.
func _show_player() -> void:
	var name := _player_name()
	if name == _shown_name:
		return
	_shown_name = name
	print("[HM] player name: %s (%s)" % [name, "Steam" if Net.steam_persona() != "" else "saved settings"])
	_name_label.text = name
	_avatar_letter.text = name.left(1).to_upper()
	_avatar.add_theme_stylebox_override(&"panel", _box(Color.from_hsv(float(absi(hash(name)) % 360) / 360.0, 0.5, 0.55), 18, 0))
	if _page == 0:
		_refill()


func _tick() -> void:
	_poll_lan()
	_show_player()
	if _main_menu != null and is_instance_valid(_main_menu) and _main_menu.visible:
		_main_menu.visible = false
	if _away != "":
		var w := UIManager.find_window(StringName(_away))
		if w != null and w.is_open:
			_away_seen = true
		elif not Net.is_online() and (_away_seen or Time.get_ticks_msec() - _away_since > 8000):
			# closed (or never opened): back to HM's screen
			_away = ""
			_show(true)


func _go(page: int) -> void:
	_page = page
	for i in _pages.size():
		_pages[i].visible = i == page
	for i in _nav_lines.size():
		_nav_lines[i].color = C_ACCENT if i == page else Color(0, 0, 0, 0)
		_nav[i].add_theme_color_override(&"font_color", C_TEXT if i == page else C_DIM)
	var shown := _pages[page]
	shown.modulate.a = 0.0
	create_tween().tween_property(shown, "modulate:a", 1.0, 0.16)
	_refill()


# ------------------------------------------------------------------------------------------------ connecting

## CONNECT: first the server's own mods (hm_server_mods.gd: downloaded and turned on, after the player said yes to
## this server once), a restart when the game needs one for them (HM comes back straight into this server), then in.
func _connect_to(r: Dictionary, trusted := false) -> void:
	if r.is_empty() or Net.is_online() or _preparing:
		return
	_preparing = true
	_say(_t("Mirando los mods del servidor…", "Looking at the server's mods…"), false)
	var prep: Dictionary = await _server_mods.prepare(String(r["address"]), int(r["port"]), trusted or _trusted(r),
		func(text: String) -> void: _say(text, false))
	_preparing = false
	if prep.has("ask"):
		var names := PackedStringArray()
		var code := false
		for m: Dictionary in prep["ask"]:
			names.append("%s %s" % [m.get("name", m["id"]), m.get("version", "")])
			code = code or bool(m.get("runs_code", false))
		var yes: bool = await _confirm(_t("Este servidor usa mods", "This server uses mods"),
			_t("Para entrar hay que descargar del servidor:\n%s", "To join, these come from the server:\n%s") % "\n".join(names)
			+ ("\n\n" + _t("Algunos ejecutan código en tu PC. Descárgalos solo si confías en este servidor.",
				"Some run code on your PC. Only download them if you trust this server.") if code else ""),
			_t("DESCARGAR Y ENTRAR", "DOWNLOAD AND JOIN"))
		if yes:
			_trust(r)
			_connect_to(r, true)
		else:
			_say(_t("No se descargó nada.", "Nothing was downloaded."), false)
		return
	if not bool(prep.get("ok", false)):
		_say(String(prep.get("message", "")), true)
		return
	if bool(prep.get("restart", false)):
		# the game loads these mods at start: HM starts again and joins this server by itself
		_say(_t("Reiniciando HM para cargar los mods del servidor…", "Restarting HM to load the server's mods…"), false)
		await get_tree().create_timer(0.8).timeout
		OS.create_process(OS.get_executable_path(), ["--rendering-driver", "d3d12", "--", "--no-intro",
			"--hm-connect=%s" % _endpoint(String(r["address"]), int(r["port"]))])
		get_tree().quit()
		return
	var recent := _read_list(RECENT_FILE).filter(func(f) -> bool: return _key(f) != _key(r))
	recent.push_front({"name": String(r["name"]), "address": String(r["address"]), "port": int(r["port"])})
	_write_list(RECENT_FILE, recent.slice(0, RECENT_MAX))
	_say(_t("Conectando a %s…", "Connecting to %s…") % r["name"], false)
	if not Net.join_game(String(r["address"]), int(r["port"]), _player_name()):
		_say(_t("No se pudo conectar: %s", "Could not connect: %s") % Net.last_error, true)


# ------------------------------------------------------------------------------------------------ servers

func _all_rows(sources: Array) -> Array:
	var out: Array = []
	var seen := {}
	var favs := {}
	for f in _read_list(FAV_FILE):
		favs[_key(f)] = true
	var live := {}
	for s in _lan.values() + _official + _public:
		live[_key(_row_from(s))] = s
	for s in sources:
		var row := _row_from(live.get(_key(_row_from(s)), s))   # a saved server shows its live numbers
		if row.is_empty() or seen.has(_key(row)):
			continue
		seen[_key(row)] = true
		row["fav"] = favs.has(_key(row))
		out.append(row)
	return out


func _rows() -> Array:
	var sources: Array
	match _tab:
		1: sources = _read_list(FAV_FILE)
		2: sources = _read_list(RECENT_FILE)
		_: sources = _lan.values() + _official + _public + _read_list(FAV_FILE)
	var out := _all_rows(sources)
	var q := _search.text.strip_edges().to_lower() if _search != null else ""
	out = out.filter(func(r: Dictionary) -> bool:
		return q == "" or ("%s %s %s" % [r["name"], r["motd"], r["address"]]).to_lower().contains(q))
	if _tab != 2:
		out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a["players"] != b["players"]:
				return a["players"] > b["players"]
			return String(a["name"]).to_lower() < String(b["name"]).to_lower())
	return out


func _row_from(s: Variant) -> Dictionary:
	if not s is Dictionary:
		return {}
	var address := _bare(String(s.get("address", "")))
	var port := int(s.get("port", DEFAULT_PORT))
	if address == "" or port < 1 or port > 65535:
		return {}
	var name := String(s.get("name", "")).strip_edges()
	return {"name": name if name != "" else _endpoint(address, port), "motd": String(s.get("motd", "")).strip_edges(),
		"address": address, "port": port, "players": int(s.get("players", -1)), "max": int(s.get("max_players", 0)),
		"lan": bool(s.get("lan", false)), "version": String(s.get("game_version", "")),
		"mods": String(s.get("mods", "")), "mods_ws": String(s.get("mods_ws", "")), "known": s.has("mods")}


func _refill() -> void:
	if _list == null or not visible:
		return
	if _page == 0:
		_fill_home()
	else:
		_fill_servers()


func _fill_servers() -> void:
	for i in _tabs.size():
		_tabs[i].add_theme_stylebox_override(&"normal", _box(C_ACCENT if i == _tab else C_FIELD, 6, 14))
		_tabs[i].add_theme_stylebox_override(&"hover", _box(C_ACCENT_HI if i == _tab else C_GLASS2, 6, 14))
		_tabs[i].add_theme_color_override(&"font_color", Color.WHITE if i == _tab else C_DIM)
	for c in _list.get_children():
		c.queue_free()
	var rows := _rows()
	_count.text = _t("%d servidores", "%d servers") % rows.size()
	if rows.is_empty():
		var empty := _label([_t("No hay servidores a la vista. Escribe una IP:puerto en el buscador y pulsa Enter, o pon un directorio de servidores.",
				"No servers in sight. Type an IP:port in the search box and press Enter, or set a server directory."),
			_t("Sin favoritos todavía: pulsa la estrella de un servidor.", "No favorites yet: press a server's star."),
			_t("Aún no has entrado a ningún servidor.", "You have not joined any server yet.")][_tab], 15, C_MUTED)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.custom_minimum_size = Vector2(0, 140)
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(empty)
	for r in rows:
		_list.add_child(_server_row(r))
	_fill_detail()


func _server_row(r: Dictionary) -> Control:
	var selected := not _selected.is_empty() and _key(_selected) == _key(r)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size.y = 64
	var normal := _box(Color(C_ACCENT, 0.16) if selected else Color(0, 0, 0, 0), 6, 12, 3 if selected else 0)
	panel.add_theme_stylebox_override(&"panel", normal)
	panel.mouse_entered.connect(func() -> void:
		if not selected:
			panel.add_theme_stylebox_override(&"panel", _box(C_HOVER, 6, 12)))
	panel.mouse_exited.connect(func() -> void: panel.add_theme_stylebox_override(&"panel", normal))
	panel.gui_input.connect(func(e: InputEvent) -> void:
		var click := e as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			_selected = r
			if click.double_click:
				_connect_to(r)
			else:
				_fill_servers())
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 14)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(line)
	line.add_child(_emblem(r, 42, 18))
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override(&"separation", 1)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var title := _label(r["name"], 16, C_TEXT, true)
	title.clip_text = true
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	if r["lan"]:
		top.add_child(_chip("LAN", C_OK))
	info.add_child(top)
	var motd := _label(r["motd"] if r["motd"] != "" else _endpoint(r["address"], r["port"]), 13, C_DIM)
	motd.clip_text = true
	info.add_child(motd)
	line.add_child(info)
	var version := _label(String(r["version"]) if r["version"] != "" else "—", 13, C_DIM)
	version.custom_minimum_size.x = 90
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_child(version)
	line.add_child(_players(r))
	var star := Button.new()
	star.flat = true
	star.focus_mode = Control.FOCUS_NONE
	star.text = ICON_STAR_ON if r["fav"] else ICON_STAR
	star.custom_minimum_size.x = 40
	star.add_theme_font_override(&"font", _icons)
	star.add_theme_font_size_override(&"font_size", 16)
	star.add_theme_color_override(&"font_color", C_ACCENT_HI if r["fav"] else C_MUTED)
	star.add_theme_color_override(&"font_hover_color", C_ACCENT_HI)
	star.pressed.connect(_toggle_favorite.bind(r))
	line.add_child(star)
	return panel


## "12/32" with a thin bar under it.
func _players(r: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 96
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override(&"separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var full: bool = r["max"] > 0 and r["players"] >= r["max"]
	var count := _label("%d / %d" % [r["players"], r["max"]] if r["players"] >= 0 else "—", 14,
		C_BAD if full else C_TEXT, true)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	box.add_child(count)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(96, 4)
	bar.max_value = maxi(1, int(r["max"]))
	bar.value = maxi(0, int(r["players"]))
	bar.add_theme_stylebox_override(&"background", _box(C_FIELD, 2, 0))
	bar.add_theme_stylebox_override(&"fill", _box(C_BAD if full else C_ACCENT, 2, 0))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(bar)
	return box


## The picked server: banner, description, numbers, mods, CONNECT.
func _fill_detail() -> void:
	for c in _detail.get_children():
		c.queue_free()
	if _selected.is_empty():
		var none := _label(_t("Elige un servidor de la lista", "Pick a server from the list"), 16, C_MUTED)
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		none.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		none.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_detail.add_child(none)
		return
	var r := _selected
	var banner := PanelContainer.new()
	banner.custom_minimum_size.y = 150
	var hue := float(absi(hash(r["name"])) % 360) / 360.0
	var grad := StyleBoxTexture.new()
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color.from_hsv(hue, 0.65, 0.55))
	g.gradient.set_color(1, Color.from_hsv(fposmod(hue + 0.08, 1.0), 0.8, 0.18))
	g.fill_from = Vector2(0, 0)
	g.fill_to = Vector2(1, 1)
	grad.texture = g
	banner.add_theme_stylebox_override(&"panel", grad)
	var initial := _label(String(r["name"]).left(1).to_upper(), 64, Color(1, 1, 1, 0.9), true)
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.add_child(initial)
	_detail.add_child(banner)
	var body := VBoxContainer.new()
	body.add_theme_constant_override(&"separation", 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 18)
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_child(body)
	_detail.add_child(pad)
	var name := _label(r["name"], 22, C_TEXT, true)
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(name)
	if r["motd"] != "":
		var motd := _label(r["motd"], 14, C_DIM)
		motd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(motd)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 16)
	grid.add_theme_constant_override(&"v_separation", 6)
	var mine := String(ProjectSettings.get_setting("application/config/version", ""))
	var version := String(r["version"]) if r["version"] != "" else "—"
	if r["version"] != "" and mine != "" and mine != r["version"]:
		version += "  " + _t("(tú: %s)", "(you: %s)") % mine
	for pair in [[_t("Dirección", "Address"), _endpoint(r["address"], r["port"])],
			[_t("Jugadores", "Players"), "%d / %d" % [r["players"], r["max"]] if r["players"] >= 0 else "—"],
			["HOOD", version]]:
		grid.add_child(_label(String(pair[0]).to_upper(), 12, C_MUTED, true))
		grid.add_child(_label(String(pair[1]), 14, C_TEXT))
	body.add_child(grid)
	var mods := _mods_text(r, HoodMods.fingerprint())
	if mods != "":
		body.add_child(_label("MODS", 12, C_MUTED, true))
		var rich := RichTextLabel.new()
		rich.bbcode_enabled = true
		rich.fit_content = true
		rich.scroll_active = false
		rich.add_theme_font_override(&"normal_font", _font)
		rich.add_theme_font_size_override(&"normal_font_size", 14)
		rich.add_theme_color_override(&"default_color", C_DIM)
		rich.text = mods
		rich.meta_clicked.connect(func(meta: Variant) -> void: OS.shell_open("steam://url/CommunityFilePage/%s" % str(meta)))
		body.add_child(rich)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(fill)
	var go := _accent_button(_t("CONECTAR", "CONNECT"), func() -> void: _connect_to(r))
	body.add_child(go)
	var under := HBoxContainer.new()
	under.add_theme_constant_override(&"separation", 8)
	var fav := _flat_button(_t("Quitar de favoritos", "Unfavorite") if r.get("fav", false) else _t("Añadir a favoritos", "Add to favorites"),
		func() -> void: _toggle_favorite(r))
	fav.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	under.add_child(fav)
	var copy := _flat_button(_t("Copiar IP", "Copy IP"), func() -> void:
		DisplayServer.clipboard_set(_endpoint(r["address"], r["port"]))
		_say(_t("IP copiada.", "IP copied."), false))
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	under.add_child(copy)
	body.add_child(under)


## The server's gameplay mods against the ones on here: missing ones with a Workshop number get a link (Steam opens
## the item; the game also offers them when it connects).
func _mods_text(r: Dictionary, mine: String) -> String:
	if not r["known"]:
		return ""
	var need := String(r["mods"]).split(",", false)
	if need.is_empty():
		return _t("Sin mods de juego.", "No gameplay mods.")
	var ws := String(r["mods_ws"]).split(",")
	var have := mine.split(",", false)
	var parts := PackedStringArray()
	for i in need.size():
		var id := need[i].get_slice("@", 0)
		var number := ws[i].to_int() if i < ws.size() else 0
		if have.has(need[i]):
			parts.append("[color=#%s]✓[/color] %s" % [C_OK.to_html(false), id])
		elif number > 0:
			parts.append("[color=#%s]✗[/color] %s  [url=%d]Workshop ›[/url]" % [C_BAD.to_html(false), id, number])
		else:
			parts.append("[color=#%s]✗[/color] %s  [color=#%s](%s)[/color]" % [C_BAD.to_html(false), id,
				C_MUTED.to_html(false), _t("pídeselo al servidor", "ask the server")])
	return "\n".join(parts)


func _toggle_favorite(r: Dictionary) -> void:
	var favs := _read_list(FAV_FILE)
	var kept := favs.filter(func(f) -> bool: return _key(f) != _key(r))
	if kept.size() == favs.size():
		kept.append({"name": r["name"], "address": r["address"], "port": r["port"]})
	_write_list(FAV_FILE, kept)
	if _key(_selected) == _key(r):
		_selected["fav"] = kept.size() > favs.size()
	_refill()


## Enter in the search box: an address (IP, IP:port, [IPv6]:port, name) connects to it.
func _join_typed(value: String) -> void:
	var s := _bare(value)
	var port := DEFAULT_PORT
	var address := s
	if s.begins_with("[") and s.find("]") > 0:
		address = s.substr(1, s.find("]") - 1)
		if s.find("]:") > 0:
			port = _port(s.substr(s.find("]:") + 2))
	elif s.count(":") == 1:
		address = s.get_slice(":", 0)
		port = _port(s.get_slice(":", 1))
	if address.is_valid_ip_address() or s.count(".") >= 1 and not s.contains(" "):
		_selected = {"name": _endpoint(address, port), "motd": "", "address": address, "port": port, "players": -1,
			"max": 0, "lan": false, "version": "", "mods": "", "mods_ws": "", "known": false, "fav": false}
		_connect_to(_selected)


# ------------------------------------------------------------------------------------------------ home

func _fill_home() -> void:
	for c in _home.get_children():
		c.queue_free()
	var hero := PanelContainer.new()
	hero.custom_minimum_size.y = 230
	var grad := StyleBoxTexture.new()
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color(C_ACCENT, 0.55))
	g.gradient.set_color(1, Color(0.05, 0.05, 0.08, 0.85))
	g.fill_from = Vector2(0, 0)
	g.fill_to = Vector2(1, 1)
	grad.texture = g
	grad.content_margin_left = 40
	grad.content_margin_right = 40
	grad.content_margin_top = 34
	grad.content_margin_bottom = 34
	hero.add_theme_stylebox_override(&"panel", grad)
	var hero_box := VBoxContainer.new()
	hero_box.add_theme_constant_override(&"separation", 8)
	hero.add_child(hero_box)
	hero_box.add_child(_label(_t("BIENVENIDO DE VUELTA", "WELCOME BACK"), 14, Color(1, 1, 1, 0.7), true))
	hero_box.add_child(_label(_player_name().to_upper(), 40, C_TEXT, true))
	hero_box.add_child(_label(_t("HOOD Malevolence · solo servidores", "HOOD Malevolence · servers only"), 15, Color(1, 1, 1, 0.7)))
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero_box.add_child(fill)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override(&"separation", 12)
	var recent := _all_rows(_read_list(RECENT_FILE))
	if not recent.is_empty():
		var last: Dictionary = recent[0]
		var play := _accent_button(_t("JUGAR · %s", "PLAY · %s") % last["name"], func() -> void: _connect_to(last))
		play.custom_minimum_size.x = 320
		actions.add_child(play)
	var browse := _flat_button(_t("VER SERVIDORES", "BROWSE SERVERS"), func() -> void: _go(1))
	browse.custom_minimum_size = Vector2(220, 52)
	actions.add_child(browse)
	hero_box.add_child(actions)
	_home.add_child(hero)
	for section in [[_t("FAVORITOS", "FAVORITES"), _all_rows(_read_list(FAV_FILE))],
			[_t("JUGADOS RECIENTEMENTE", "RECENTLY PLAYED"), recent]]:
		var rows: Array = section[1]
		if rows.is_empty():
			continue
		_home.add_child(_label(section[0], 13, C_MUTED, true))
		var cards := HBoxContainer.new()
		cards.add_theme_constant_override(&"separation", 12)
		for r in rows.slice(0, 4):
			cards.add_child(_card(r))
		_home.add_child(cards)
	if recent.is_empty() and _read_list(FAV_FILE).is_empty():
		var hint := _label(_t("Aún no has jugado en ningún servidor. Entra en SERVIDORES para elegir uno.",
			"You have not played on any server yet. Open SERVERS to pick one."), 15, C_DIM)
		_home.add_child(hint)


func _card(r: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(250, 0)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override(&"panel", _box(C_GLASS, 10, 16))
	card.mouse_entered.connect(func() -> void: card.add_theme_stylebox_override(&"panel", _box(C_GLASS2, 10, 16)))
	card.mouse_exited.connect(func() -> void: card.add_theme_stylebox_override(&"panel", _box(C_GLASS, 10, 16)))
	card.gui_input.connect(func(e: InputEvent) -> void:
		var click := e as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			_selected = r
			_go(1))
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 12)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(line)
	line.add_child(_emblem(r, 46, 20))
	var info := VBoxContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := _label(r["name"], 15, C_TEXT, true)
	title.clip_text = true
	info.add_child(title)
	info.add_child(_label("%d / %d" % [r["players"], r["max"]] if r["players"] >= 0 else _endpoint(r["address"], r["port"]), 13, C_DIM))
	line.add_child(info)
	return card


# ------------------------------------------------------------------------------------------------ lists from outside

func _refresh() -> void:
	_http_official.cancel_request()
	_http_official.request(OFFICIAL_LIST)
	var base := _url_edit.text.strip_edges().trim_suffix("/")
	if base == "":
		return
	if not base.begins_with("https://") and not RegEx.create_from_string("^http://(?:localhost|127\\.0\\.0\\.1)(?::[0-9]+)?(?:/|$)").search(base):
		_say(_t("La URL del directorio tiene que ser HTTPS.", "The directory URL must use HTTPS."), true)
		return
	_write_text(DIRECTORY_FILE, base)
	_http.cancel_request()
	if _http.request(base + "/api/servers", PackedStringArray(["Accept: application/json"])) == OK:
		_say(_t("Buscando servidores…", "Looking for servers…"), false)


func _on_directory(result: int, code: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	var parsed = JSON.parse_string(body.get_string_from_utf8()) if result == HTTPRequest.RESULT_SUCCESS and code == 200 else null
	if not parsed is Dictionary or not parsed.get("servers") is Array:
		_say(_t("No se pudo leer el directorio (HTTP %d).", "Could not read the directory (HTTP %d).") % code, true)
		return
	_public = parsed["servers"]
	_say(_t("Servidores encontrados: %d", "Servers found: %d") % _public.size(), false)
	_refill()


## Dedicated servers on this network (and this PC) announce themselves on UDP 27099.
func _poll_lan() -> void:
	if not _lan_in.is_bound():
		if _lan_tried:
			return   # the port is taken (another program listens): no LAN list
		_lan_tried = true
		if _lan_in.bind(LAN_PORT) != OK:
			return
	var now := Time.get_ticks_msec()
	var changed := false
	while _lan_in.get_available_packet_count() > 0:
		var data = JSON.parse_string(_lan_in.get_packet().get_string_from_utf8())
		var ip := _lan_in.get_packet_ip()
		if not data is Dictionary or not data.get("info") is Dictionary:
			continue
		var info: Dictionary = (data["info"] as Dictionary).duplicate()
		var id := "%s:%d" % [String(info.get("id", ip)), int(info.get("port", 0))]
		var old: Dictionary = _lan.get(id, {})
		info["address"] = "127.0.0.1" if ip == "127.0.0.1" or old.get("address", "") == "127.0.0.1" else ip
		info["lan"] = true
		info["seen"] = now
		changed = changed or old.is_empty() or old.get("address") != info["address"] \
			or int(old.get("players", -1)) != int(info.get("players", -1)) or old.get("mods") != info.get("mods")
		_lan[id] = info
	for id in _lan.keys():
		if now - int(_lan[id]["seen"]) > LAN_FORGET_MS:
			_lan.erase(id)
			changed = true
	if changed:
		if not _selected.is_empty():
			for s in _lan.values():
				if _key(s) == _key(_selected):
					var fav: bool = _selected.get("fav", false)
					_selected = _row_from(s)
					_selected["fav"] = fav
		_refill()


# ------------------------------------------------------------------------------------------------ screen

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = _theme()
	add_child(_root)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	var shader := Shader.new()
	shader.code = BLUR_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter(&"tint", C_TINT)
	backdrop.material = mat
	_root.add_child(backdrop)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.add_theme_constant_override(&"separation", 0)
	_root.add_child(col)
	col.add_child(_top_bar())

	var area := MarginContainer.new()
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		area.add_theme_constant_override("margin_" + side, 28)
	col.add_child(area)
	_home = VBoxContainer.new()
	_home.add_theme_constant_override(&"separation", 16)
	area.add_child(_home)
	_pages.append(_home)
	var servers := _servers_page()
	area.add_child(servers)
	_pages.append(servers)

	_toast = _label("", 14, C_DIM)
	_toast.anchor_top = 1.0
	_toast.anchor_bottom = 1.0
	_toast.offset_left = 30
	_toast.offset_top = -26
	_toast.offset_bottom = -6
	_root.add_child(_toast)
	_build_dialog()
	_server_mods = preload("hm_server_mods.gd").new()
	add_child(_server_mods)
	_show_player()
	_go(0)


## A yes / no question over the screen (a server's mods).
func _build_dialog() -> void:
	_dialog = ColorRect.new()
	(_dialog as ColorRect).color = Color(0.02, 0.01, 0.04, 0.7)
	_dialog.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialog.visible = false
	_root.add_child(_dialog)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialog.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(560, 0)
	var sb := _box(C_GLASS2, 12, 26)
	sb.content_margin_top = 22
	sb.content_margin_bottom = 22
	sb.border_color = Color(C_ACCENT, 0.6)
	sb.set_border_width_all(1)
	card.add_theme_stylebox_override(&"panel", sb)
	center.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 14)
	card.add_child(col)
	_dialog_title = _label("", 22, C_TEXT, true)
	col.add_child(_dialog_title)
	_dialog_text = _label("", 15, C_DIM)
	_dialog_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialog_text.custom_minimum_size.x = 508
	col.add_child(_dialog_text)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(_flat_button(_t("CANCELAR", "CANCEL"), func() -> void: _answered.emit(false)))
	_dialog_yes = _accent_button("", func() -> void: _answered.emit(true))
	_dialog_yes.custom_minimum_size.x = 240
	row.add_child(_dialog_yes)
	col.add_child(row)


func _confirm(title: String, text: String, yes_text: String) -> bool:
	_dialog_title.text = title
	_dialog_text.text = text
	_dialog_yes.text = yes_text
	_dialog.visible = true
	if OS.get_cmdline_user_args().has("--hm-dialog-shot"):   # tests: a picture of the question, then CANCEL
		(func() -> void:
			var hm := get_node(^"/root/HoodMalevolence")
			while hm.get_children().any(func(n: Node) -> bool: return n is CanvasLayer and (n as CanvasLayer).layer == 120):
				await get_tree().create_timer(0.5).timeout   # HM's intro card (hm_intro.gd) still over it
			await get_tree().create_timer(1.0).timeout
			get_viewport().get_texture().get_image().save_png("user://hm_shot_dialog.png")
			_answered.emit(false)).call()
	var yes: bool = await _answered
	_dialog.visible = false
	return yes


## The servers the player said yes to (their mods download without asking again).
func _trusted(r: Dictionary) -> bool:
	return _read_list(TRUST_FILE).has(_key(r))


func _trust(r: Dictionary) -> void:
	var list := _read_list(TRUST_FILE)
	if not list.has(_key(r)):
		list.append(_key(r))
		_write_list(TRUST_FILE, list)


func _top_bar() -> Control:
	var bar := PanelContainer.new()
	var style := _box(C_BAR, 0, 28)
	style.content_margin_top = 0
	style.content_margin_bottom = 0
	style.border_width_bottom = 1
	style.border_color = C_LINE
	bar.add_theme_stylebox_override(&"panel", style)
	var line := HBoxContainer.new()
	line.custom_minimum_size.y = 68
	line.add_theme_constant_override(&"separation", 4)
	bar.add_child(line)
	var logo := HBoxContainer.new()
	logo.add_theme_constant_override(&"separation", 8)
	logo.add_child(_picture("res://hm/logo.png", Vector2(52, 52)))
	logo.add_child(_picture("res://hm/wordmark.png", Vector2(134, 50)))
	line.add_child(logo)
	var gap2 := Control.new()
	gap2.custom_minimum_size.x = 40
	line.add_child(gap2)
	var items := [[_t("INICIO", "HOME"), func() -> void: _go(0)], [_t("SERVIDORES", "SERVERS"), func() -> void: _go(1)],
		[_t("AJUSTES", "SETTINGS"), func() -> void: _away_to(&"menu_settings", true)]]
	for i in items.size():
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override(&"separation", 0)
		var b := Button.new()
		b.text = items[i][0]
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 65)
		b.add_theme_font_override(&"font", _font_bold)
		b.add_theme_font_size_override(&"font_size", 14)
		b.add_theme_color_override(&"font_color", C_DIM)
		b.add_theme_color_override(&"font_hover_color", C_TEXT)
		b.add_theme_stylebox_override(&"normal", _box(Color(0, 0, 0, 0), 0, 18))
		b.add_theme_stylebox_override(&"hover", _box(Color(0, 0, 0, 0), 0, 18))
		b.add_theme_stylebox_override(&"pressed", _box(Color(0, 0, 0, 0), 0, 18))
		b.pressed.connect(items[i][1])
		cell.add_child(b)
		var under := ColorRect.new()
		under.custom_minimum_size.y = 3
		under.color = Color(0, 0, 0, 0)
		cell.add_child(under)
		line.add_child(cell)
		if i < 2:
			_nav.append(b)
			_nav_lines.append(under)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(spacer)
	var profile := HBoxContainer.new()
	profile.add_theme_constant_override(&"separation", 10)
	profile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_avatar = PanelContainer.new()
	_avatar.custom_minimum_size = Vector2(36, 36)
	_avatar_letter = _label("", 16, Color.WHITE, true)
	_avatar_letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_avatar_letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_avatar.add_child(_avatar_letter)
	profile.add_child(_avatar)
	var who := VBoxContainer.new()
	who.alignment = BoxContainer.ALIGNMENT_CENTER
	who.add_theme_constant_override(&"separation", -3)
	_name_label = _label("", 14, C_TEXT, true)
	who.add_child(_name_label)
	who.add_child(_label("Steam", 11, C_OK))
	profile.add_child(who)
	line.add_child(profile)
	var gap3 := Control.new()
	gap3.custom_minimum_size.x = 14
	line.add_child(gap3)
	var quit := Button.new()
	quit.text = ICON_POWER
	quit.tooltip_text = _t("Salir", "Quit")
	quit.focus_mode = Control.FOCUS_NONE
	quit.custom_minimum_size = Vector2(40, 40)
	quit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	quit.add_theme_font_override(&"font", _icons)
	quit.add_theme_font_size_override(&"font_size", 15)
	quit.add_theme_stylebox_override(&"normal", _box(C_FIELD, 20, 0))
	quit.add_theme_stylebox_override(&"hover", _box(C_ACCENT, 20, 0))
	quit.add_theme_stylebox_override(&"pressed", _box(C_ACCENT_HI, 20, 0))
	quit.pressed.connect(func() -> void: get_tree().quit())
	line.add_child(quit)
	return bar


func _servers_page() -> Control:
	var page := HBoxContainer.new()
	page.add_theme_constant_override(&"separation", 20)
	var left := PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_stylebox_override(&"panel", _box(C_GLASS, 10, 18))
	page.add_child(left)
	var lcol := VBoxContainer.new()
	lcol.add_theme_constant_override(&"separation", 12)
	left.add_child(lcol)
	var head := HBoxContainer.new()
	head.add_theme_constant_override(&"separation", 8)
	for i in 3:
		var b := _flat_button([_t("Todos", "All"), _t("Favoritos", "Favorites"), _t("Historial", "History")][i], func() -> void:
			_tab = i
			_fill_servers())
		b.custom_minimum_size = Vector2(0, 36)
		_tabs.append(b)
		head.add_child(b)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_search = LineEdit.new()
	_search.placeholder_text = _t("Buscar servidor o IP:puerto…", "Search a server or IP:port…")
	_search.custom_minimum_size = Vector2(300, 36)
	_search.text_changed.connect(func(_s: String) -> void: _fill_servers())
	_search.text_submitted.connect(_join_typed)
	head.add_child(_search)
	head.add_child(_icon_button(ICON_REFRESH, _t("Actualizar", "Refresh"), _refresh))
	head.add_child(_icon_button(ICON_GEAR, _t("Directorio de servidores", "Server directory"),
		func() -> void: _url_row.visible = not _url_row.visible))
	lcol.add_child(head)

	_url_row = HBoxContainer.new()
	_url_row.visible = false
	_url_row.add_theme_constant_override(&"separation", 8)
	_url_edit = LineEdit.new()
	_url_edit.placeholder_text = _t("URL de un directorio de servidores (https://…)", "Server directory URL (https://…)")
	_url_edit.text = FileAccess.get_file_as_string(DIRECTORY_FILE).strip_edges() if FileAccess.file_exists(DIRECTORY_FILE) else ""
	_url_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_url_edit.custom_minimum_size.y = 36
	_url_edit.text_submitted.connect(func(_s: String) -> void: _refresh())
	_url_row.add_child(_url_edit)
	_url_row.add_child(_flat_button(_t("Guardar", "Save"), _refresh))
	lcol.add_child(_url_row)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 14)
	var c0 := Control.new()
	c0.custom_minimum_size.x = 56
	columns.add_child(c0)
	var c1 := _label(_t("SERVIDOR", "SERVER"), 11, C_MUTED, true)
	c1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(c1)
	var c2 := _label(_t("VERSIÓN", "VERSION"), 11, C_MUTED, true)
	c2.custom_minimum_size.x = 90
	c2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	columns.add_child(c2)
	var c3 := _label(_t("JUGADORES", "PLAYERS"), 11, C_MUTED, true)
	c3.custom_minimum_size.x = 96
	c3.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	columns.add_child(c3)
	var c4 := Control.new()
	c4.custom_minimum_size.x = 50
	columns.add_child(c4)
	lcol.add_child(columns)
	var sep := ColorRect.new()
	sep.color = C_LINE
	sep.custom_minimum_size.y = 1
	lcol.add_child(sep)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lcol.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 2)
	scroll.add_child(_list)
	_count = _label("", 12, C_MUTED)
	lcol.add_child(_count)

	var right := PanelContainer.new()
	right.custom_minimum_size.x = 390
	var rstyle := _box(C_GLASS, 10, 0)
	rstyle.content_margin_top = 0
	rstyle.content_margin_bottom = 0
	right.add_theme_stylebox_override(&"panel", rstyle)
	right.clip_contents = true
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override(&"separation", 0)
	right.add_child(_detail)
	page.add_child(right)
	return page


func _theme() -> Theme:
	var t := Theme.new()
	t.default_font = _font
	t.default_font_size = 15
	t.set_stylebox(&"normal", &"Button", _box(C_FIELD, 6, 14))
	t.set_stylebox(&"hover", &"Button", _box(C_GLASS2, 6, 14))
	t.set_stylebox(&"pressed", &"Button", _box(C_GLASS2.lightened(0.1), 6, 14))
	t.set_stylebox(&"disabled", &"Button", _box(C_FIELD, 6, 14))
	t.set_stylebox(&"focus", &"Button", StyleBoxEmpty.new())
	t.set_color(&"font_color", &"Button", C_TEXT)
	t.set_color(&"font_hover_color", &"Button", Color.WHITE)
	t.set_color(&"font_pressed_color", &"Button", Color.WHITE)
	t.set_color(&"font_disabled_color", &"Button", C_MUTED)
	t.set_stylebox(&"normal", &"LineEdit", _box(C_FIELD, 6, 12))
	var focus := _box(C_FIELD, 6, 12)
	focus.border_color = C_ACCENT
	focus.set_border_width_all(1)
	t.set_stylebox(&"focus", &"LineEdit", focus)
	t.set_color(&"font_color", &"LineEdit", C_TEXT)
	t.set_color(&"font_placeholder_color", &"LineEdit", C_MUTED)
	t.set_color(&"caret_color", &"LineEdit", C_ACCENT_HI)
	t.set_color(&"font_color", &"Label", C_TEXT)
	var grabber := _box(Color(1, 1, 1, 0.18), 4, 0)
	t.set_stylebox(&"grabber", &"VScrollBar", grabber)
	t.set_stylebox(&"grabber_highlight", &"VScrollBar", _box(Color(1, 1, 1, 0.3), 4, 0))
	t.set_stylebox(&"grabber_pressed", &"VScrollBar", _box(C_ACCENT, 4, 0))
	t.set_stylebox(&"scroll", &"VScrollBar", _box(Color(0, 0, 0, 0), 4, 2))
	return t


func _box(color: Color, radius := 0, pad := 10, accent_left := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	if accent_left > 0:
		s.border_width_left = accent_left
		s.border_color = C_ACCENT_HI
	return s


## One of HM's own pictures (hm/*.png next to HM.exe), fitted in [param size].
func _picture(path: String, size: Vector2) -> TextureRect:
	var pic := TextureRect.new()
	pic.texture = ImageTexture.create_from_image(Image.load_from_file(path))
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.custom_minimum_size = size
	pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pic


func _emblem(r: Dictionary, size: int, font: int) -> Control:
	var emblem := PanelContainer.new()
	emblem.custom_minimum_size = Vector2(size, size)
	emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	emblem.add_theme_stylebox_override(&"panel", _box(Color.from_hsv(float(absi(hash(r["name"])) % 360) / 360.0, 0.6, 0.5), 8, 0))
	var letter := _label(String(r["name"]).left(1).to_upper(), font, Color.WHITE, true)
	letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	emblem.add_child(letter)
	return emblem


func _chip(text: String, color: Color) -> Control:
	var chip := PanelContainer.new()
	var s := _box(Color(color, 0.16), 4, 6)
	s.content_margin_top = 1
	s.content_margin_bottom = 1
	chip.add_theme_stylebox_override(&"panel", s)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_child(_label(text, 11, color, true))
	return chip


func _accent_button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 52
	b.clip_text = true
	b.add_theme_font_override(&"font", _font_bold)
	b.add_theme_font_size_override(&"font_size", 17)
	b.add_theme_color_override(&"font_color", Color.WHITE)
	b.add_theme_stylebox_override(&"normal", _box(C_ACCENT, 8, 18))
	b.add_theme_stylebox_override(&"hover", _box(C_ACCENT_HI, 8, 18))
	b.add_theme_stylebox_override(&"pressed", _box(C_ACCENT.darkened(0.2), 8, 18))
	b.pressed.connect(on_press)
	return b


func _icon_button(icon: String, tip: String, on_press: Callable) -> Button:
	var b := _flat_button(icon, on_press)
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(36, 36)
	b.add_theme_font_override(&"font", _icons)
	b.add_theme_font_size_override(&"font_size", 14)
	return b


func _flat_button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 40
	b.add_theme_font_override(&"font", _font_bold)
	b.add_theme_font_size_override(&"font_size", 14)
	b.pressed.connect(on_press)
	return b


func _label(text: String, size: int, color: Color, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override(&"font", _font_bold if bold else _font)
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	return l


func _say(text: String, bad: bool) -> void:
	_toast.text = text
	_toast.add_theme_color_override(&"font_color", C_BAD if bad else C_DIM)


# ------------------------------------------------------------------------------------------------ helpers

func _read_list(path: String) -> Array:
	var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if data is Array else []


func _write_list(path: String, rows: Array) -> void:
	_write_text(path, JSON.stringify(rows, "\t"))


func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)


static func _key(r: Variant) -> String:
	return "%s:%d" % [_bare(String(r.get("address", ""))).to_lower(), int(r.get("port", DEFAULT_PORT))] \
		if r is Dictionary else ""


static func _port(s: String) -> int:
	var p := s.strip_edges().to_int()
	return p if p > 0 and p < 65536 else DEFAULT_PORT


static func _bare(address: String) -> String:
	var s := address.strip_edges()
	for scheme in ["http://", "https://", "udp://"]:
		if s.to_lower().begins_with(scheme):
			s = s.substr(scheme.length())
	return s.get_slice("/", 0)


static func _endpoint(address: String, port: int) -> String:
	return ("[%s]:%d" if address.contains(":") else "%s:%d") % [address, port]

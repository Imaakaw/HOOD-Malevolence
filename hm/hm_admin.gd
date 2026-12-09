extends Node
## HM's admin panel (F9) for HOOD Dedicated Server. The server's side is hood_server/server_admin.gd, a node at
## /root/HoodServer/HoodServerAdmin: this node sits at the same path in HM (hm.gd makes it) and has the same five
## RPCs (Godot matches them by name and order), so the panel asks the server and the server answers here.
## Who may use it: the server owner types `setgroup "Name" admin|mod` in the server console while that player plays.
## admin = everything, mod = players (heal, kick) and announcements. The server checks the group again on every
## command. An account name alone proves nothing (a server without Steam can't check it), so with the group the
## server sends this game a secret admin key; HM keeps it per server (KEYS_FILE) and shows it when F9 opens.

const KEYS_FILE := "user://hm_admin_keys.json"   # "server address:port" -> admin key that server gave us

const C_GLASS := Color(0.07, 0.07, 0.095, 0.97)
const C_FIELD := Color(1, 1, 1, 0.06)
const C_HOVER := Color(1, 1, 1, 0.1)
const C_LINE := Color(1, 1, 1, 0.08)
const C_ACCENT := Color(0.6, 0.2, 0.88)
const C_ACCENT_HI := Color(0.75, 0.36, 1.0)
const C_TEXT := Color(0.95, 0.95, 0.97)
const C_DIM := Color(0.66, 0.66, 0.72)
const C_MUTED := Color(0.44, 0.44, 0.5)
const C_OK := Color(0.4, 0.86, 0.5)

var _es := TranslationServer.get_locale().begins_with("es")
var _font: SystemFont
var _bold: SystemFont
var _ui: CanvasLayer
var _root: Control
var _out: Label
var _group_chip: Label
var _who: ItemList
var _items: ItemList
var _cars: ItemList
var _search: LineEdit
var _count: SpinBox
var _money: LineEdit
var _announce: LineEdit
var _cmd: LineEdit
var _hour: HSlider
var _pages: Array[Control] = []
var _page_buttons: Array[Button] = []
var _admin_only: Array[Control] = []
var _my_group := ""
var _was_cinematic := false


func _t(es: String, en: String) -> String:
	return es if _es else en


func _init() -> void:
	name = "HoodServerAdmin"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Segoe UI", "Helvetica Neue", "Arial"])
	_bold = SystemFont.new()
	_bold.font_names = _font.font_names
	_bold.font_weight = 700
	_build()
	if OS.get_cmdline_user_args().has("--hm-admin-test"):   # tests: open the panel in a session, ask "status"
		Net.session_started.connect(func() -> void: _admin_test.call_deferred())


func _admin_test() -> void:
	await get_tree().create_timer(10.0).timeout
	_open()
	await get_tree().create_timer(3.0).timeout
	get_viewport().get_texture().get_image().save_png("user://hm_shot_admin.png")
	_send("status")
	await get_tree().create_timer(2.0).timeout
	print("[HM] admin panel: group '%s', server says: %s" % [_my_group, _out.text])
	get_tree().quit()


# ------------------------------------------------------------------------------------------------ the server's RPCs

@rpc("authority", "call_local", "reliable")
func _rpc_announce(text: String) -> void:
	UIManager.toast(_t("Admin: %s", "Admin: %s") % text, UIManager.ToastKind.INFO, 6.0)


## Sent to the server with our admin key for it (it answers with _rpc_panel); never run here.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(_key: String) -> void:
	pass


## Sent to the server (it answers with _rpc_reply); never run here.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_cmd(_line: String) -> void:
	pass


@rpc("authority", "call_remote", "reliable")
func _rpc_panel(group: String, players: Array) -> void:
	_my_group = group
	if not _root.visible:
		return
	if group == "":
		_close()
		UIManager.toast(_t("No tienes acceso de admin en este servidor. El dueño escribe en la consola del servidor: setgroup \"%s\" admin",
			"No admin access on this server. The owner types in the server console: setgroup \"%s\" admin") % Net.local_player_name,
			UIManager.ToastKind.ERROR, 8.0)
		return
	for c in _admin_only:
		c.visible = group == "admin"
	_show_page(0 if group == "admin" else 2)
	_group_chip.text = group.to_upper()
	_fill_players(players)
	_say(_t("Conectado como %s.", "Signed in as %s.") % group, false)


@rpc("authority", "call_remote", "reliable")
func _rpc_reply(text: String, players: Array) -> void:
	_say(text, false)
	_fill_players(players)


## The server made us admin / mod: its key, kept for the next time.
@rpc("authority", "call_remote", "reliable")
func _rpc_key(key: String) -> void:
	var server := _server()
	if server == "" or key.length() != 64:
		return
	var keys := _keys()
	keys[server] = key
	var f := FileAccess.open(KEYS_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(keys))


func _keys() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(KEYS_FILE)) if FileAccess.file_exists(KEYS_FILE) else null
	return data if data is Dictionary else {}


## "address:port" of the server we play on ("" when not on one).
func _server() -> String:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var host: ENetPacketPeer = enet.get_peer(NetUtil.SERVER_ID) if enet != null else null
	return "%s:%d" % [host.get_remote_address(), host.get_remote_port()] if host != null else ""


func _hello() -> void:
	_rpc_hello.rpc_id(NetUtil.SERVER_ID, String(_keys().get(_server(), "")))


# ------------------------------------------------------------------------------------------------ panel

func _input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	var k := (e as InputEventKey).keycode
	if k == KEY_F9 or (k == KEY_ESCAPE and _root.visible):
		var focus := get_viewport().gui_get_focus_owner()
		if not _root.visible and (UIManager.is_chat_composing() or focus is LineEdit or focus is TextEdit):
			return
		if _root.visible:
			_close()
		elif Net.is_online() and not Net.is_server():
			_open()
		get_viewport().set_input_as_handled()


func _open() -> void:
	_root.visible = true
	_was_cinematic = UIManager.cinematic
	UIManager.set_cinematic(true)
	_group_chip.text = "…"
	_say(_t("Preguntando al servidor…", "Asking the server…"), false)
	_fill_lists()
	_hello()


func _close() -> void:
	if _root.visible:
		_root.visible = false
		UIManager.set_cinematic(_was_cinematic)


func _send(line: String) -> void:
	_say("…", false)
	_rpc_cmd.rpc_id(NetUtil.SERVER_ID, line)


## The player every action is for: the one picked in the list, or you.
func _target() -> String:
	var sel := _who.get_selected_items()
	return "#%d" % int(_who.get_item_metadata(sel[0])) if not sel.is_empty() else "#%d" % multiplayer.get_unique_id()


func _fill_players(players: Array) -> void:
	var keep := _target()
	_who.clear()
	for r in players:
		var i := _who.add_item("%s%s%s" % [r[1], "   [%s]" % r[2] if String(r[2]) != "" else "",
			"   " + _t("(tú)", "(you)") if int(r[0]) == multiplayer.get_unique_id() else ""])
		_who.set_item_metadata(i, int(r[0]))
		if "#%d" % int(r[0]) == keep:
			_who.select(i)


func _fill_lists() -> void:
	_items.clear()
	var f := _search.text.strip_edges().to_lower()
	var ids := Array(ItemDB.items.keys())
	ids.sort()
	for id in ids:
		var it: ItemData = ItemDB.get_item(id)
		if it == null or (f != "" and not String(id).contains(f) and not it.display_name.to_lower().contains(f)):
			continue
		var i := _items.add_item("%s%s   %s" % ["[W] " if it.is_weapon() else "", tr(it.display_name), id])
		_items.set_item_metadata(i, String(id))
		if it.icon != null:
			_items.set_item_icon(i, it.icon)
	_cars.clear()
	for r in CarDealerCatalog.ROWS:
		var i := _cars.add_item("%s   (%s)" % [r["name"], r["id"]])
		_cars.set_item_metadata(i, String(r["id"]))


func _show_page(index: int) -> void:
	for i in _pages.size():
		_pages[i].visible = i == index
		_page_buttons[i].add_theme_stylebox_override(&"normal", _box(C_ACCENT if i == index else C_FIELD, 6, 14))
		_page_buttons[i].add_theme_color_override(&"font_color", Color.WHITE if i == index else C_DIM)


func _say(text: String, _bad: bool) -> void:
	_out.text = text


# ------------------------------------------------------------------------------------------------ building

func _build() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 125
	add_child(_ui)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	_root.theme = _theme()
	_ui.add_child(_root)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.01, 0.04, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(1040, 640)
	var sb := _box(C_GLASS, 12, 22)
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	sb.border_color = Color(C_ACCENT, 0.6)
	sb.set_border_width_all(1)
	card.add_theme_stylebox_override(&"panel", sb)
	center.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 14)
	card.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override(&"separation", 12)
	var logo := TextureRect.new()
	logo.texture = ImageTexture.create_from_image(Image.load_from_file("res://hm/logo.png"))
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(40, 40)
	head.add_child(logo)
	var title := VBoxContainer.new()
	title.add_theme_constant_override(&"separation", -3)
	title.add_child(_label(_t("PANEL DE ADMIN", "ADMIN PANEL"), 22, C_TEXT, true))
	title.add_child(_label(_t("F9 o Esc para cerrar", "F9 or Esc to close"), 12, C_MUTED))
	head.add_child(title)
	var chip := PanelContainer.new()
	var cs := _box(Color(C_ACCENT, 0.25), 4, 8)
	cs.content_margin_top = 2
	cs.content_margin_bottom = 2
	chip.add_theme_stylebox_override(&"panel", cs)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_group_chip = _label("", 12, C_ACCENT_HI, true)
	chip.add_child(_group_chip)
	head.add_child(chip)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	head.add_child(_button(_t("Cerrar", "Close"), _close))
	col.add_child(head)

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override(&"separation", 18)
	col.add_child(row)

	# players: the target of every action (nobody picked = you)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override(&"separation", 8)
	row.add_child(left)
	left.add_child(_label(_t("JUGADORES  ·  elige uno (ninguno = tú)", "PLAYERS  ·  pick one (none = you)"), 11, C_MUTED, true))
	_who = ItemList.new()
	_who.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_who.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_who)
	var pb := HBoxContainer.new()
	pb.add_theme_constant_override(&"separation", 6)
	left.add_child(pb)
	for b in [[_t("Curar", "Heal"), func() -> void: _send("heal " + _target())],
			[_t("Expulsar", "Kick"), func() -> void: _send("kick " + _target())],
			[_t("Actualizar", "Refresh"), func() -> void: _hello()]]:
		var btn := _button(b[0], b[1])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.add_child(btn)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override(&"separation", 10)
	row.add_child(right)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override(&"separation", 6)
	right.add_child(tabs)
	var titles := [_t("Dinero y objetos", "Money & items"), _t("Vehículos", "Vehicles"), _t("Servidor", "Server")]
	for i in titles.size():
		var b := _button(titles[i], func() -> void: _show_page(i))
		_page_buttons.append(b)
		tabs.add_child(b)
	_admin_only.append(_page_buttons[0])
	_admin_only.append(_page_buttons[1])

	# money & items
	var give := VBoxContainer.new()
	give.size_flags_vertical = Control.SIZE_EXPAND_FILL
	give.add_theme_constant_override(&"separation", 8)
	right.add_child(give)
	_pages.append(give)
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override(&"separation", 6)
	give.add_child(mrow)
	_money = _edit("1000")
	_money.text = "1000"
	_money.custom_minimum_size.x = 160
	mrow.add_child(_money)
	mrow.add_child(_accent(_t("Dar dinero", "Give money"), func() -> void:
		_send("money %s %s" % [_target(), _money.text.strip_edges()])))
	_search = _edit(_t("Buscar objetos y armas (de mods también)…", "Search items and weapons (mods included)…"))
	_search.text_changed.connect(func(_s: String) -> void: _fill_lists())
	give.add_child(_search)
	_items = ItemList.new()
	_items.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_items.fixed_icon_size = Vector2i(24, 24)
	give.add_child(_items)
	var irow := HBoxContainer.new()
	irow.add_theme_constant_override(&"separation", 6)
	give.add_child(irow)
	_count = SpinBox.new()
	_count.min_value = 1
	_count.max_value = 9999
	_count.value = 1
	irow.add_child(_count)
	irow.add_child(_accent(_t("Dar objeto", "Give item"), func() -> void:
		var sel := _items.get_selected_items()
		if not sel.is_empty():
			_send("give %s %s %d" % [_target(), _items.get_item_metadata(sel[0]), int(_count.value)])))

	# vehicles
	var cars := VBoxContainer.new()
	cars.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cars.add_theme_constant_override(&"separation", 8)
	right.add_child(cars)
	_pages.append(cars)
	_cars = ItemList.new()
	_cars.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_cars.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cars.add_child(_cars)
	cars.add_child(_accent(_t("Aparecer al lado del jugador", "Spawn next to the player"), func() -> void:
		var sel := _cars.get_selected_items()
		if not sel.is_empty():
			_send("car %s %s" % [_target(), _cars.get_item_metadata(sel[0])])))

	# server
	var srv := VBoxContainer.new()
	srv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	srv.add_theme_constant_override(&"separation", 10)
	right.add_child(srv)
	_pages.append(srv)
	srv.add_child(_label(_t("ANUNCIO PARA TODOS", "ANNOUNCEMENT FOR EVERYONE"), 11, C_MUTED, true))
	var arow := HBoxContainer.new()
	arow.add_theme_constant_override(&"separation", 6)
	srv.add_child(arow)
	_announce = _edit(_t("Escribe un anuncio…", "Write an announcement…"))
	_announce.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arow.add_child(_announce)
	arow.add_child(_accent(_t("Anunciar", "Announce"), func() -> void:
		if _announce.text.strip_edges() != "":
			_send("announce " + _announce.text)
			_announce.clear()))
	var hour_title := _label(_t("HORA DEL DÍA", "TIME OF DAY"), 11, C_MUTED, true)
	srv.add_child(hour_title)
	_admin_only.append(hour_title)
	var trow := HBoxContainer.new()
	trow.add_theme_constant_override(&"separation", 6)
	srv.add_child(trow)
	_admin_only.append(trow)
	_hour = HSlider.new()
	_hour.min_value = 0
	_hour.max_value = 24
	_hour.step = 1
	_hour.value = 12
	_hour.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hour.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	trow.add_child(_hour)
	var hour_text := _label("12:00", 14, C_TEXT, true)
	hour_text.custom_minimum_size.x = 56
	_hour.value_changed.connect(func(v: float) -> void: hour_text.text = "%02d:00" % int(v))
	trow.add_child(hour_text)
	trow.add_child(_button(_t("Poner hora", "Set hour"), func() -> void: _send("time %d" % int(_hour.value))))
	var save := _button(_t("Guardar el mundo", "Save the world"), func() -> void: _send("save"))
	srv.add_child(save)
	_admin_only.append(save)
	var cmd_title := _label(_t("COMANDO DEL SERVIDOR", "SERVER COMMAND"), 11, C_MUTED, true)
	srv.add_child(cmd_title)
	_admin_only.append(cmd_title)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override(&"separation", 6)
	srv.add_child(crow)
	_admin_only.append(crow)
	_cmd = _edit(_t("help para ver los comandos", "help for the commands"))
	_cmd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cmd.text_submitted.connect(func(t: String) -> void:
		_send(t)
		_cmd.clear())
	crow.add_child(_cmd)
	crow.add_child(_accent(_t("Ejecutar", "Run"), func() -> void:
		_send(_cmd.text)
		_cmd.clear()))

	var out_box := PanelContainer.new()
	out_box.add_theme_stylebox_override(&"panel", _box(C_FIELD, 6, 12))
	_out = _label("", 13, C_OK)
	_out.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_out.custom_minimum_size = Vector2(0, 40)
	out_box.add_child(_out)
	col.add_child(out_box)
	_show_page(0)


func _theme() -> Theme:
	var t := Theme.new()
	t.default_font = _font
	t.default_font_size = 14
	t.set_stylebox(&"normal", &"Button", _box(C_FIELD, 6, 14))
	t.set_stylebox(&"hover", &"Button", _box(C_HOVER, 6, 14))
	t.set_stylebox(&"pressed", &"Button", _box(C_HOVER, 6, 14))
	t.set_stylebox(&"focus", &"Button", StyleBoxEmpty.new())
	t.set_color(&"font_color", &"Button", C_TEXT)
	t.set_color(&"font_hover_color", &"Button", Color.WHITE)
	t.set_stylebox(&"normal", &"LineEdit", _box(C_FIELD, 6, 12))
	var focus := _box(C_FIELD, 6, 12)
	focus.border_color = C_ACCENT
	focus.set_border_width_all(1)
	t.set_stylebox(&"focus", &"LineEdit", focus)
	t.set_color(&"font_color", &"LineEdit", C_TEXT)
	t.set_color(&"font_placeholder_color", &"LineEdit", C_MUTED)
	t.set_color(&"caret_color", &"LineEdit", C_ACCENT_HI)
	t.set_stylebox(&"panel", &"ItemList", _box(Color(0, 0, 0, 0.25), 8, 8))
	t.set_stylebox(&"focus", &"ItemList", StyleBoxEmpty.new())
	t.set_stylebox(&"selected", &"ItemList", _box(Color(C_ACCENT, 0.35), 4, 6))
	t.set_stylebox(&"selected_focus", &"ItemList", _box(Color(C_ACCENT, 0.45), 4, 6))
	t.set_stylebox(&"hovered", &"ItemList", _box(C_HOVER, 4, 6))
	t.set_color(&"font_color", &"ItemList", C_TEXT)
	t.set_color(&"font_selected_color", &"ItemList", Color.WHITE)
	t.set_constant(&"v_separation", &"ItemList", 6)
	t.set_stylebox(&"grabber_area", &"HSlider", _box(C_ACCENT, 3, 0))
	t.set_stylebox(&"slider", &"HSlider", _box(C_FIELD, 3, 0))
	t.set_color(&"font_color", &"Label", C_TEXT)
	return t


func _box(color: Color, radius := 0, pad := 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = 7
	s.content_margin_bottom = 7
	return s


func _label(text: String, size: int, color: Color, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.add_theme_font_override(&"font", _bold if bold else _font)
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	return l


func _edit(hint: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.custom_minimum_size.y = 36
	return e


func _button(text: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 36
	b.add_theme_font_override(&"font", _bold)
	b.pressed.connect(on_press)
	return b


func _accent(text: String, on_press: Callable) -> Button:
	var b := _button(text, on_press)
	b.add_theme_stylebox_override(&"normal", _box(C_ACCENT, 6, 16))
	b.add_theme_stylebox_override(&"hover", _box(C_ACCENT_HI, 6, 16))
	b.add_theme_stylebox_override(&"pressed", _box(C_ACCENT.darkened(0.2), 6, 16))
	b.add_theme_color_override(&"font_color", Color.WHITE)
	return b

extends CanvasLayer
## HM's start card, in place of HOOD's "made by AOZ" one (hm.gd stops that): the HOOD Malevolence logo, then the
## credit, in the same spirit: HOOD is AOZ's game, all credit to AOZ, and HM is only a launcher for dedicated servers.
## Any key, click or pad button skips it. Started by hm.gd over HM's screen; frees itself when done.

const WORDMARK := "res://hm/wordmark.png"

var _es := TranslationServer.get_locale().begins_with("es")
var _done := false
var _tween: Tween
var _bg: ColorRect


func _init() -> void:
	layer = 120


func _t(es: String, en: String) -> String:
	return es if _es else en


func _ready() -> void:
	var bold := SystemFont.new()
	bold.font_names = PackedStringArray(["Segoe UI", "Helvetica Neue", "Arial"])
	bold.font_weight = 800
	var regular := SystemFont.new()
	regular.font_names = bold.font_names

	_bg = ColorRect.new()
	_bg.color = Color.BLACK
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_bg)

	var logo := TextureRect.new()
	logo.texture = ImageTexture.create_from_image(Image.load_from_file(WORDMARK))
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.anchor_left = 0.16
	logo.anchor_right = 0.84
	logo.anchor_top = 0.22
	logo.anchor_bottom = 0.78
	logo.modulate.a = 0.0
	_bg.add_child(logo)

	var credit := VBoxContainer.new()
	credit.set_anchors_preset(Control.PRESET_FULL_RECT)
	credit.alignment = BoxContainer.ALIGNMENT_CENTER
	credit.add_theme_constant_override(&"separation", 6)
	credit.modulate.a = 0.0
	_bg.add_child(credit)
	# always in English, whatever the game's language
	credit.add_child(_line("HOOD is a game by", 28, Color(1, 1, 1, 0.75), regular))
	credit.add_child(_line("AOZ", 170, Color.WHITE, bold))
	credit.add_child(_line("HOOD Malevolence is only a launcher for dedicated servers.", 20, Color(1, 1, 1, 0.6), regular))
	credit.add_child(_line("All credit goes to AOZ.", 20, Color(0.78, 0.45, 1.0), bold))

	_tween = create_tween()
	_tween.tween_property(logo, "modulate:a", 1.0, 0.45)
	_tween.tween_interval(1.3)
	_tween.tween_property(logo, "modulate:a", 0.0, 0.35)
	_tween.tween_property(credit, "modulate:a", 1.0, 0.4)
	_tween.tween_interval(2.2)
	_tween.tween_property(credit, "modulate:a", 0.0, 0.35)
	_tween.tween_callback(_finish)


func _line(text: String, size: int, color: Color, font: Font) -> Label:
	var l := Label.new()
	l.text = text
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override(&"font", font)
	l.add_theme_font_size_override(&"font_size", size)
	l.add_theme_color_override(&"font_color", color)
	return l


func _input(e: InputEvent) -> void:
	if not _done and e.is_pressed() and (e is InputEventKey or e is InputEventMouseButton or e is InputEventJoypadButton):
		get_viewport().set_input_as_handled()
		_finish()


## Fades the black away over HM's screen, then goes.
func _finish() -> void:
	if _done:
		return
	_done = true
	if _tween != null:
		_tween.kill()
	var out := create_tween()
	out.tween_property(_bg, "modulate:a", 0.0, 0.3)
	out.tween_callback(queue_free)

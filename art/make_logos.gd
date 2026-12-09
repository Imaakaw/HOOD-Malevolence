extends Node
## Makes HM's logos: the cat without its outer white (flood fill from the border, so its own white stays), the
## wordmark without any white, both cropped; and hm.ico (PNG entries 256..16) from the cat.

func _ready() -> void:
	var dir := ProjectSettings.globalize_path("res://")
	var cat := Image.load_from_file(dir + "in/cat.webp")
	cat.convert(Image.FORMAT_RGBA8)
	print("cat corners alpha: ", cat.get_pixel(0, 0).a, " ", cat.get_pixel(cat.get_width() - 1, cat.get_height() - 1).a)
	if cat.get_pixel(0, 0).a > 0.5:   # no transparency of its own: take the outer white away
		_flood_clear(cat)
	cat = _crop(cat)
	var word := Image.load_from_file(dir + "in/wordmark.webp")
	word.convert(Image.FORMAT_RGBA8)
	print("wordmark corner alpha: ", word.get_pixel(0, 0).a)
	for y in (word.get_height() if word.get_pixel(0, 0).a > 0.5 else 0):
		for x in word.get_width():
			var c := word.get_pixel(x, y)
			word.set_pixel(x, y, _soft(c))
	word = _crop(word)
	if word.get_width() > 1400:
		word.resize(1400, int(word.get_height() * 1400.0 / word.get_width()), Image.INTERPOLATE_LANCZOS)
	var logo := cat.duplicate()
	if logo.get_width() > 512 or logo.get_height() > 512:
		var k := 512.0 / maxf(logo.get_width(), logo.get_height())
		logo.resize(int(logo.get_width() * k), int(logo.get_height() * k), Image.INTERPOLATE_LANCZOS)
	logo.save_png(dir + "out/logo.png")
	word.save_png(dir + "out/wordmark.png")
	# square canvas for the icon
	var side := maxi(cat.get_width(), cat.get_height())
	var sq := Image.create(side, side, false, Image.FORMAT_RGBA8)
	sq.blit_rect(cat, Rect2i(Vector2i.ZERO, cat.get_size()), Vector2i((side - cat.get_width()) / 2, (side - cat.get_height()) / 2))
	var pngs: Array[PackedByteArray] = []
	var sizes := [256, 128, 64, 48, 32, 24, 16]
	for s in sizes:
		var im := sq.duplicate()
		im.resize(s, s, Image.INTERPOLATE_LANCZOS)
		pngs.append(im.save_png_to_buffer())
	var f := FileAccess.open(dir + "out/hm.ico", FileAccess.WRITE)
	f.store_16(0); f.store_16(1); f.store_16(sizes.size())
	var offset := 6 + 16 * sizes.size()
	for i in sizes.size():
		f.store_8(sizes[i] % 256); f.store_8(sizes[i] % 256); f.store_8(0); f.store_8(0)
		f.store_16(1); f.store_16(32); f.store_32(pngs[i].size()); f.store_32(offset)
		offset += pngs[i].size()
	for p in pngs:
		f.store_buffer(p)
	f.close()
	print("logos done: cat %s, wordmark %s" % [logo.get_size(), word.get_size()])
	get_tree().quit()


## A near-white, grey pixel fades out (soft edge); anything coloured stays.
static func _soft(c: Color) -> Color:
	var lo := minf(c.r, minf(c.g, c.b))
	var hi := maxf(c.r, maxf(c.g, c.b))
	if lo < 0.78 or hi - lo > 0.12:
		return c
	var a := clampf((1.0 - lo) / 0.22, 0.0, 1.0)
	return Color(c.r, c.g, c.b, minf(c.a, a))


func _flood_clear(im: Image) -> void:
	var w := im.get_width()
	var h := im.get_height()
	var seen := PackedByteArray()
	seen.resize(w * h)
	var stack := PackedInt32Array()
	for x in w:
		stack.append(x); stack.append((h - 1) * w + x)
	for y in h:
		stack.append(y * w); stack.append(y * w + w - 1)
	while not stack.is_empty():
		var i: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		if seen[i]:
			continue
		seen[i] = 1
		var x := i % w
		var y := i / w
		var c := im.get_pixel(x, y)
		var s := _soft(c)
		if s.a >= 0.999 and c.a >= 0.999:
			continue   # not background: the outline stops the fill
		im.set_pixel(x, y, s)
		if x > 0: stack.append(i - 1)
		if x < w - 1: stack.append(i + 1)
		if y > 0: stack.append(i - w)
		if y < h - 1: stack.append(i + w)


static func _crop(im: Image) -> Image:
	return im.get_region(im.get_used_rect())

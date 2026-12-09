extends Node
## Before HM joins a server: the server's own mods. A HOOD Dedicated Server lists them on its game port + 1
## (http://<server>:<port + 1>/mods.json, hood_server/server_mod_share.gd). Mods we don't have, or have in another
## version, are downloaded into user://mods (the game's own loader looks there too), each file checked by MD5; then
## the game's loader turns the server's mods on (with the player's consent: hm_ui.gd asks once per server) and turns
## off gameplay mods that server doesn't run, so its mod check lets us in. A server that shares nothing (or another
## kind of host) is joined as it is.

const MODS := "user://mods"

var _http: HTTPRequest
var _es := TranslationServer.get_locale().begins_with("es")


func _t(es: String, en: String) -> String:
	return es if _es else en


func _init() -> void:
	name = "HMServerMods"


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.use_threads = true   # the game's loading stalls the main thread for seconds: requests go on regardless
	add_child(_http)


## {ok, shared, restart, got} or {ok: false, message} or {ok: false, ask: [server mods to download]}.
## [param trusted]: the player said yes to this server's mods. [param progress]: (text) for the screen.
func prepare(address: String, port: int, trusted: bool, progress: Callable) -> Dictionary:
	var base := "http://%s:%d" % [("[%s]" % address) if address.contains(":") else address, port + 1]
	var list: Variant = await _get_json(base + "/mods.json")
	var mods := HoodMods.loader()
	if not list is Dictionary or not (list as Dictionary).get("mods") is Array or mods == null:
		return {"ok": true, "shared": false}
	var mine := {}
	for row: Dictionary in mods.call(&"list"):
		mine[String(row["id"])] = row
	var server_ids := {}
	var get: Array = []
	for m in list["mods"]:
		if not m is Dictionary or String(m.get("id", "")) == "":
			continue
		server_ids[String(m["id"])] = true
		var have: Variant = mine.get(String(m["id"]))
		if have == null or String(have.get("version", "")) != String(m.get("version", "")):
			get.append(m)
	if not get.is_empty() and not trusted:
		return {"ok": false, "ask": get}
	for i in get.size():
		var m: Dictionary = get[i]
		progress.call(_t("Descargando los mods del servidor (%d/%d): %s", "Downloading the server's mods (%d/%d): %s")
			% [i + 1, get.size(), String(m.get("name", m["id"]))])
		var err := await _download(base, m)
		if err != "":
			return {"ok": false, "message": err}
	if not get.is_empty():
		mods.call(&"refresh", false)
	var restart := false
	for id: String in server_ids:
		var row: Dictionary = mods.call(&"mod", id)
		if row.is_empty():
			return {"ok": false, "message": _t("No se pudo instalar el mod %s del servidor.", "Could not install the server's mod %s.") % id}
		mods.call(&"grant_consent", id)
		if not bool(row.get("running", false)):
			var r: Dictionary = mods.call(&"switch", id, true)
			if not bool(r.get("ok", false)):
				return {"ok": false, "message": "%s: %s" % [id, String(r.get("reason", _t("no se puede encender", "can't be turned on")))]}
			restart = restart or not bool(r.get("live", false))
	# gameplay mods this server doesn't run would make it turn us away
	for row: Dictionary in mods.call(&"list"):
		if bool(row.get("running", false)) and String(row.get("kind", "")) == HoodMods.KIND_GAMEPLAY \
				and not server_ids.has(String(row["id"])):
			var r: Dictionary = mods.call(&"switch", String(row["id"]), false)
			restart = restart or not bool(r.get("live", false))
	return {"ok": true, "shared": true, "restart": restart or bool(mods.call(&"needs_restart")), "got": get.size()}


func _get_json(url: String) -> Variant:
	_http.download_file = ""
	_http.timeout = 10.0   # a host that shares nothing answers at once (port closed); a dead link must not hang
	if _http.request(url) != OK:
		return null
	var res: Array = await _http.request_completed
	if res[0] != HTTPRequest.RESULT_SUCCESS or res[1] != 200:
		return null
	return JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())


## One mod: a folder (every file) or a packed .zip / .pck, into user://mods. "" when done, else why not.
func _download(base: String, m: Dictionary) -> String:
	var root := ProjectSettings.globalize_path(MODS)
	var files: Dictionary = m.get("files", {})
	var jobs: Array = []   # [url, target, md5]
	if m.has("dir"):
		var dir_name := String(m["dir"])
		if not _safe(dir_name):
			return _t("El servidor mandó un nombre de mod no válido.", "The server sent a bad mod name.")
		var dir := root.path_join(dir_name)
		_remove(dir, root)
		for rel: String in files:
			if not _safe(rel):
				return _t("El servidor mandó una ruta no válida: %s", "The server sent a bad path: %s") % rel
			var url_rel := PackedStringArray()
			for part in rel.split("/"):
				url_rel.append(part.uri_encode())
			jobs.append([base + "/mods/" + dir_name.uri_encode() + "/" + "/".join(url_rel), dir.path_join(rel), String(files[rel])])
	elif m.has("file"):
		var file_name := String(m["file"])
		if not _safe(file_name) or file_name.contains("/"):
			return _t("El servidor mandó un nombre de mod no válido.", "The server sent a bad mod name.")
		jobs.append([base + "/mods/" + file_name.uri_encode(), root.path_join(file_name), String(files.get(file_name, ""))])
	_http.timeout = 0.0   # big files take as long as they take
	for job: Array in jobs:
		DirAccess.make_dir_recursive_absolute(String(job[1]).get_base_dir())
		_http.download_file = String(job[1])
		if _http.request(String(job[0])) != OK:
			return _t("No se pudo descargar %s.", "Could not download %s.") % String(job[1]).get_file()
		var res: Array = await _http.request_completed
		if res[0] != HTTPRequest.RESULT_SUCCESS or res[1] != 200 or FileAccess.get_md5(String(job[1])) != String(job[2]):
			_http.download_file = ""
			return _t("No se pudo descargar %s del servidor.", "Could not download %s from the server.") % String(job[1]).get_file()
	_http.download_file = ""
	return ""


## A relative path from a server: no "..", no drive, no backslash, no leading slash.
static func _safe(path: String) -> bool:
	return path != "" and not path.contains("..") and not path.begins_with("/") and not path.contains(":") \
		and not path.contains("\\")


## An old copy of a server mod goes before the new one comes (only ever inside user://mods).
static func _remove(dir: String, root: String) -> void:
	if not dir.begins_with(root + "/") or not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_remove(dir.path_join(d), root)
	DirAccess.remove_absolute(dir)

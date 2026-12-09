extends Node
## Before HM joins a server: the server's own mods. A HOOD Dedicated Server lists them on its game port + 1
## (http://<server>:<port + 1>/mods.json, hood_server/server_mod_share.gd). Mods we don't have, or have in another
## version, are downloaded into user://mods/<mod id> (the game's own loader looks there too), each file checked by
## SHA-256; then the game's loader turns the server's mods on and turns off gameplay mods that server doesn't run, so
## its mod check lets us in. The player is asked first every time something is downloaded or turned on (hm_ui.gd).
## A server that shares nothing (or another kind of host) is joined as it is.
## Everything a server sends is untrusted: ids must be valid mod ids, paths plain relative names, sizes capped.
## shortcut: plain HTTP, so someone on the network path could swap a file and its hash together; the player's yes
## is the guard. Upgrade: sign the list with a key the server shows in the server list.

const MODS := "user://mods"
const MAX_FILES := 2000
const MAX_FILE_BYTES := 1073741824   # 1 GB per file
const MAX_LIST_BYTES := 1048576

var _http: HTTPRequest
var _es := TranslationServer.get_locale().begins_with("es")
var _segment := RegEx.create_from_string("^[A-Za-z0-9 _()+\\-][A-Za-z0-9 _.()+\\-]*$")


func _t(es: String, en: String) -> String:
	return es if _es else en


func _init() -> void:
	name = "HMServerMods"


func _ready() -> void:
	_http = HTTPRequest.new()
	_http.use_threads = true   # the game's loading stalls the main thread for seconds: requests go on regardless
	add_child(_http)


## {ok, shared, restart, got} or {ok: false, message} or {ok: false, ask: [mods to download or turn on]}.
## [param allowed]: the player just said yes. [param progress]: (text) for the screen.
func prepare(address: String, port: int, allowed: bool, progress: Callable) -> Dictionary:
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
	var turn_on: Array = []
	for m: Variant in list["mods"]:
		if not m is Dictionary or not HoodMods.valid_id(String(m.get("id", ""))):
			continue
		var id := String(m["id"])
		server_ids[id] = true
		var have: Variant = mine.get(id)
		if have == null or String(have.get("version", "")) != String(m.get("version", "")):
			get.append(m)
		elif not bool(have.get("running", false)):
			turn_on.append(have)
	if not (get.is_empty() and turn_on.is_empty()) and not allowed:
		return {"ok": false, "ask": get + turn_on}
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
	_http.body_size_limit = MAX_LIST_BYTES
	_http.timeout = 10.0   # a host that shares nothing answers at once (port closed); a dead link must not hang
	if _http.request(url) != OK:
		return null
	var res: Array = await _http.request_completed
	if res[0] != HTTPRequest.RESULT_SUCCESS or res[1] != 200:
		return null
	return JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())


## One mod: a folder (every file) into user://mods/<id>, or a packed .zip / .pck as user://mods/<id>.<zip|pck>.
## "" when done, else why not.
func _download(base: String, m: Dictionary) -> String:
	var bad := _t("El servidor mandó un mod no válido: %s", "The server sent a bad mod: %s") % String(m["id"])
	var root := ProjectSettings.globalize_path(MODS)
	var id := String(m["id"])
	if not m.get("files") is Dictionary or (m["files"] as Dictionary).size() > MAX_FILES:
		return bad
	var files: Dictionary = m["files"]
	var jobs: Array = []   # [url, target, sha256]
	if m.get("dir") is String:
		var dir_name := String(m["dir"])
		if not _safe(dir_name) or dir_name.contains("/"):
			return bad
		var dir := root.path_join(id)
		for key: Variant in files:
			if not key is String or not files[key] is String or not _safe(String(key)):
				return bad
			var rel := String(key)
			var url_rel := PackedStringArray()
			for part in rel.split("/"):
				url_rel.append(part.uri_encode())
			jobs.append([base + "/mods/" + dir_name.uri_encode() + "/" + "/".join(url_rel), dir.path_join(rel), String(files[rel])])
	elif m.get("file") is String:
		var file_name := String(m["file"])
		var ext := file_name.get_extension().to_lower()
		if not _safe(file_name) or file_name.contains("/") or not ext in ["zip", "pck"] or not files.get(file_name) is String:
			return bad
		jobs.append([base + "/mods/" + file_name.uri_encode(), root.path_join("%s.%s" % [id, ext]), String(files[file_name])])
	else:
		return bad
	# the old copy of this mod, in whichever form we saved it, goes first
	_remove(root.path_join(id), root)
	for ext in ["zip", "pck"]:
		DirAccess.remove_absolute(root.path_join("%s.%s" % [id, ext]))
	_http.timeout = 0.0   # big files take as long as they take
	_http.body_size_limit = MAX_FILE_BYTES
	for job: Array in jobs:
		DirAccess.make_dir_recursive_absolute(String(job[1]).get_base_dir())
		_http.download_file = String(job[1])
		if _http.request(String(job[0])) != OK:
			_http.download_file = ""
			return _t("No se pudo descargar %s.", "Could not download %s.") % String(job[1]).get_file()
		var res: Array = await _http.request_completed
		if res[0] != HTTPRequest.RESULT_SUCCESS or res[1] != 200 or FileAccess.get_sha256(String(job[1])) != String(job[2]):
			_http.download_file = ""
			DirAccess.remove_absolute(String(job[1]))
			return _t("No se pudo descargar %s del servidor.", "Could not download %s from the server.") % String(job[1]).get_file()
	_http.download_file = ""
	return ""


## A relative path from a server: plain names joined by "/" (letters, digits, space, _ . ( ) + -), no part that is
## empty, "." / "..", starts with a dot or ends with a dot or space (Windows would change it).
func _safe(path: String) -> bool:
	if path == "" or path.length() > 240:
		return false
	for part in path.split("/"):
		if _segment.search(part) == null or part.ends_with(".") or part.ends_with(" "):
			return false
	return true


## An old copy of a server mod goes before the new one comes (only ever a folder inside user://mods).
static func _remove(dir: String, root: String) -> void:
	if not dir.begins_with(root + "/") or dir.get_base_dir() != root or not DirAccess.dir_exists_absolute(dir):
		return
	_remove_tree(dir)


static func _remove_tree(dir: String) -> void:
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_remove_tree(dir.path_join(d))
	DirAccess.remove_absolute(dir)

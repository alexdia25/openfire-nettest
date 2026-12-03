@tool
extends EditorPlugin
## Puts the game's pack into every export (alexdia25/openfire#140; the engine's docs/STARTING_A_GAME.md step 5), and the build id (netplay N4). packs/ has a .gdignore,
## so the editor never imports the pack's PNGs as textures (the engine reads a pack straight from its files), and export filters never
## look inside an ignored folder. This adds every file under PACK, as it is, at its own res:// path.

const PACK := "res://packs/nettest"

var _export: EditorExportPlugin


func _enter_tree() -> void:
	_export = _PackExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)


class _PackExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "NettestPack"

	func _export_begin(_features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
		for f in files_under(PACK):
			add_file(f, FileAccess.get_file_as_bytes(f), false)
		# the build id two machines compare before they play together (netplay N4, openfire#152, wiki document 199; NetIdentity.build)
		add_file(NetIdentity.BUILD_FILE, build_id().to_utf8_buffer(), false)

	## OPENFIRE_BUILD_ID if set, otherwise this checkout's commit and the engine's ("game+engine"; a "*" marks uncommitted changes).
	static func build_id() -> String:
		var env := OS.get_environment("OPENFIRE_BUILD_ID")
		if env != "":
			return env
		var parts := PackedStringArray()
		for dir in [ProjectSettings.globalize_path("res://"), ProjectSettings.globalize_path("res://addons/openfire_engine")]:
			var out := []
			if OS.execute("git", ["-C", dir, "rev-parse", "--short=10", "HEAD"], out) != 0 or out.is_empty():
				return "unknown"
			var id := String(out[0]).strip_edges()
			var st := []
			OS.execute("git", ["-C", dir, "status", "--porcelain", "--untracked-files=no"], st)
			parts.append(id + ("*" if not st.is_empty() and String(st[0]).strip_edges() != "" else ""))
		return "+".join(parts)

	## Every file under `dir`, recursively (res:// paths).
	static func files_under(dir: String) -> PackedStringArray:
		var out := PackedStringArray()
		var d := DirAccess.open(dir)
		if d == null:
			return out
		for f in d.get_files():
			out.append(dir.path_join(f))
		for sub in d.get_directories():
			out.append_array(files_under(dir.path_join(sub)))
		return out

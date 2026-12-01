@tool
extends EditorPlugin
## Puts the game's pack into every export (alexdia25/openfire#140; the engine's docs/STARTING_A_GAME.md step 5). packs/ has a .gdignore,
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

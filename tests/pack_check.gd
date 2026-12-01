# The game's own check (alexdia25/openfire#140): what openfire-nettest relies on from the engine.
#   - its pack (packs/nettest) is the base pack, a standalone project (nothing of another game under it), and it loads;
#   - the mod tool may open it for editing (project setting openfire/packs/base_pack_editable);
#   - the engine's front end starts on it and reaches the title screen, then the menu.
# Run:  godot --headless --audio-driver Dummy --path . --script res://tests/pack_check.gd
extends SceneTree

var _failures := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures += 1


func _init() -> void:
	var base := ModLoader.base_pack_dir()
	_check(base == "res://packs/nettest", "the base pack is the game's own (%s)" % base)
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(base.path_join("pack.json")))
	_check(manifest is Dictionary and String(manifest.get("base_pack", "")) == "", "it is a standalone project: no pack under it")
	_check(manifest is Dictionary and manifest.get("id") == "nettest", "its id is nettest")
	var pack := ModLoader.load_game_pack("", [])
	_check(pack != null and pack.layers.size() == 1, "it loads")
	_check(EngineConfig.base_pack_editable() and ModLoader.editor_open_problem(base) == "", "the mod tool opens it for editing")

	var flow: GameFlow = load("res://addons/openfire_engine/game/game_flow.tscn").instantiate()
	get_root().add_child(flow)
	for i in 5:
		await process_frame
	_check(flow.pack != null and flow.pack.manifest.get("id") == "nettest", "the front end runs on it")
	_check(flow.screen_id() == flow._menus.start and flow._current != null, "and starts on the title screen (%s)" % flow.screen_id())   # the title picture, or the title as text until the pack has one
	flow.show_screen("main")
	await process_frame
	_check(flow.screen_id() == "main", "the menu shows")
	flow.queue_free()

	print("pack_check: %d failure(s)" % _failures)
	quit(_failures)

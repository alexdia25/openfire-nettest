# The camera finds your vehicle from every home (the user's netplay try-out, 2026-12-08: "issues with the camera on player 2 when I
# picked blue"). The game's pack has no off-map border, so the camera stops at the map's edge. Here a person plays MAP01 from each of its
# four homes in turn (one machine, a computer on another side), and the person's vehicle must be well inside the view: not under the HUD,
# not off the screen.
# Run:
#   godot --headless --audio-driver Dummy --path . --script res://tests/camera_check.gd
extends SceneTree

const LEVEL := "MAP01"
const SIDE_NAMES := ["red (side 1)", "blue (side 2)", "yellow (side 3)", "purple (side 4)"]
const INSIDE := 0.1   ## the vehicle must be at least this fraction of the view away from every edge

var _failures := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_failures += 1


func _init() -> void:
	await process_frame
	var pack := Pack.new()
	_check(pack.load_from(ModLoader.base_pack_dir()), "the game's pack loads")
	var lv := LevelData.new()
	lv.load_from(pack.level_dir(LEVEL), pack.level_override_paths(LEVEL))
	var sides := MatchSetup.level_sides(lv)
	for s in sides:
		var ms := MatchSetup.new()
		ms.choose_level(lv, LEVEL)
		var other: int = sides[0] if s != sides[0] else sides[1]
		ms.rows = [{"kind": "person", "side": s, "skill": "", "peer": 0}, {"kind": "computer", "side": other, "skill": AIProfile.default_id(pack)}]
		ms.match_seed = 7
		var v: Node = load("res://addons/openfire_engine/game/terrain_view_3d.tscn").instantiate()
		v.level_id = LEVEL
		v.match_setup = ms
		get_root().add_child(v)
		for i in 30:
			await process_frame
		var pv: PlayerView = v.views[0]
		var veh: Vehicle = pv.ps.vehicle
		if veh == null:
			_check(false, "%s: the person has a vehicle" % SIDE_NAMES[s])
		else:
			var at := TickDraw.position(veh)
			var screen := pv.camera.unproject_position(Vector3(at.x, 0.0, at.y))
			var size := Vector2(pv.camera.get_viewport().get_visible_rect().size)
			var f := screen / size
			_check(f.x > INSIDE and f.x < 1.0 - INSIDE and f.y > INSIDE and f.y < 1.0 - INSIDE,
				"%s: the vehicle at (%d, %d) is in view, at %d%% across and %d%% down (camera at %s)" % [SIDE_NAMES[s], at.x, at.y,
				roundi(f.x * 100), roundi(f.y * 100), str(pv.camera.position.round())])
		if s == sides[0]:
			# driven half a tile from each corner of the map: still in view, and the view's near edge never past the map's
			var h := pv.camera.position.y
			var tilt := -pv.camera.rotation_degrees.x
			var map: Vector2 = v._map_size_px
			var size := Vector2(pv.camera.get_viewport().get_visible_rect().size)
			for c in [Vector2(16, 16), Vector2(map.x - 16, 16), Vector2(16, map.y - 16), Vector2(map.x - 16, map.y - 16)]:
				pv.camera.position = pv._camera_target_position(c, h, tilt)
				var f := pv.camera.unproject_position(Vector3(c.x, 0.0, c.y)) / size
				var near: float = pv.camera.position.z + pv._ground_footprint(h, tilt)[2]
				_check(f.x > 0.02 and f.x < 0.98 and f.y > 0.02 and f.y < 0.98 and near <= map.y + 0.01,
					"a vehicle at (%d, %d) is in view (%d%% across, %d%% down), the view's near edge at %d (the map ends at %d)" % [c.x, c.y,
					roundi(f.x * 100), roundi(f.y * 100), near, map.y])
		v.queue_free()
		await process_frame
	print("camera_check: %s" % ("PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(_failures)

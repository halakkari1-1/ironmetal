extends Node
## Automated playthrough for development: started by main.gd when the app is run with `-- --test=<name>`.
## Plays matches with the player's car driven by the AI, fast-forwarded, takes screenshots and reports errors.
##   --test=match   one deathmatch on each map, a screenshot per map, stats printed
##   --test=shots   lobby, garage, settings (Arabic), setup, a fight, a strike and an airdrop
##   --out=<dir>    where screenshots go

var main: Node
var out := "/tmp"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var test := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--test="):
			test = a.substr(7)
	await get_tree().process_frame
	match test:
		"match": await _matches()
		"shots": await _shots()
		"bench": await _bench()
		"fx": await _fx()
		"coords": await _coords()
		"mpshots": await _mpshots()
		"intro": await _intro()
		"profile": await _profile_shots()
		"lobby3d": await _lobby3d()
		"results": await _results()
		"offers": await _offers_shots()
		"wraith": await _wraith()
		"wheels": await _wheels()
		"victory": await _victory()
		"engines": await _engines()
		"soundcheck": await _soundcheck()
		"dumpmesh": _dumpmesh()
		"arenas": await _arenas()
		"jump": await _jump()
		"perf": await _perf()
		"mobile": await _mobile()
		"tiers": await _tiers()
		"benchmark": await _benchmark()
		"sensors": await _sensors()
		"soil": await _soil()
		"last_car": await _last_car()
		"lockon": await _lockon()
		"net_host": await _net_host()
		"net_join": await _net_join()
	# Let the mixer release any active voices before the test process exits.
	if main.game:
		main._end_game()
	for voice in Sfx.get_children():
		if voice is AudioStreamPlayer or voice is AudioStreamPlayer3D:
			voice.stop()
	await get_tree().create_timer(0.25).timeout
	get_tree().quit()


class SensorFixture:
	var charging := true
	var current := -2147483648
	var thermal := 0

	func isCharging() -> bool:
		return charging

	func getIntProperty(key: int) -> int:
		assert(key == 2)
		return current

	func getCurrentThermalStatus() -> int:
		return thermal


func _sensors() -> void:
	# Simulated readings exercise early termination without heating a real phone.
	I18n.set_lang("ar")
	var original: Dictionary = Save.state.duplicate(true)
	main._benchmark()
	var meter = main.meter
	var fixture := SensorFixture.new()
	meter._battery = fixture
	meter._power = fixture
	meter._read_sensors()
	fixture.charging = false
	meter._read_sensors()
	assert(meter._current_samples == 0)
	fixture.current = -425000
	meter._read_sensors()
	assert(meter._current_samples == 1 and meter._current_sum == 425.0)
	await get_tree().create_timer(0.7).timeout
	fixture.thermal = 2
	await get_tree().create_timer(2.1).timeout
	assert(meter.recommendation.cap == 30 and meter.recommendation.id == "low")
	assert(meter.results.size() == 1 and meter.results[0].ma == 425.0)
	meter.close()
	assert(Save.state == original and main.meter == null)
	print("TEST simulated sensors: rejected charging and missing values, converted current, stopped early on heat, no settings written")


func _benchmark() -> void:
	Save.state.lang = _arg("lang", "ar")
	I18n.set_lang(Save.state.lang)
	var old: Dictionary = Save.state.duplicate(true)
	main._settings()
	for f in 4:
		await get_tree().process_frame
	await _shot("settings")
	main._benchmark()
	for f in 12:
		await get_tree().process_frame
	main.meter.close()
	await get_tree().process_frame
	assert(main.meter == null and Engine.max_fps == 30 and Save.state == old)
	main._benchmark()
	var meter = main.meter
	await get_tree().create_timer(1.15).timeout
	await _shot("testing")
	while meter.recommendation.is_empty():
		await get_tree().process_frame
	for f in 5:
		await get_tree().process_frame
	await _shot("results")
	print("TEST benchmark ", meter.results, " pick=", meter.recommendation)
	assert(meter.results.size() == 3 and Save.state == old)
	var bad := {"id": "low", "fps": 36, "p95": 34, "gpu": 18, "step": 4, "cpu": 26}
	var mid := {"id": "medium", "fps": 59, "p95": 19, "gpu": 8, "step": 2, "cpu": 35}
	var high := {"id": "high", "fps": 60, "p95": 18, "gpu": 15, "step": 3, "cpu": 45}
	assert(meter.choose([bad]).cap == 30 and meter.choose([mid, high]).id == "medium")
	high.gpu = 0.0
	assert(meter.choose([mid, high]).id == "medium")
	mid.heat = 2
	assert(meter.choose([mid]).cap == 30 and meter.choose([mid]).id == "low")
	var pick: Dictionary = meter.recommendation
	meter.apply()
	assert(main.meter == null and Save.state.graphics == pick.id and Save.state.fps == pick.cap)
	Save.state = old
	Save.write()
	Quality.apply_setting()
	print("TEST benchmark cancel, apply, no rewards, slow device and missing GPU timer OK")


func _soil() -> void:
	Save.state.graphics = "medium"
	Quality.apply_setting()
	seed(52025)
	var g := await _start(0, "ghost", 1, "last_car")
	g.set_process(false)
	g.hud.visible = false
	var p := g.player
	var a := g.arena
	for c in g.cars:
		c.visible = c == p
	var r: Dictionary = a.ramps[0]
	var f := Vector2(r.fx, r.fz)
	var side := Vector2(f.y, -f.x)
	var start := Vector2(r.x, r.z) - f * 29.0
	var center := start + f * 12.0 + side * 3.0
	p.speed = 14.0
	p.heading = atan2(f.x, f.y)
	p.slip = 0.45
	for j in 20:
		var at := start + f * j
		p.x = at.x
		p.z = at.y
		a.soil.tick([p], p, 0.075)
	p.position = Vector3(p.x, a.height_at(p.x, p.z), p.z)
	p.rotation.y = p.heading
	var wheel := start + f * 10.0 + side * p.dims.x * 0.36
	assert(a.soil.height(wheel.x, wheel.y) < -0.03)
	assert(p.rut_depth > 0.015 and p.rut_depth <= 0.085)
	g._vertical(p, 1.0 / 60.0, p.x, p.z, true)
	assert(p.position.y < p.y)
	p.rut_depth = 0
	var at := Vector3(center.x, 0, center.y)
	g.camera.global_position = at + Vector3.UP * 8.0 - Vector3(f.x, 0, f.y) * 13.0
	g.camera.look_at(at, Vector3.UP)
	g.fx.explosion(at, 1.6, "rocket")
	a.soil.tick([], p, 0.1)
	var sink := a.soil.height(center.x, center.y)
	assert(sink < -0.55 and sink > -1.0)
	for j in 17:
		await get_tree().process_frame
	await _shot("blast")
	await get_tree().create_timer(2.4).timeout
	await _shot("crater")
	var height := a.height_at(center.x, center.y)
	p.x = center.x
	p.z = center.y
	p.y = 0.0
	for j in 80:
		g._vertical(p, 1.0 / 60.0, p.x, p.z, true)
	assert(absf(p.y - height) < 0.01)
	a.soil.crater(Vector2(r.x, r.z), 2.0)
	assert(is_zero_approx(a.soil.height(r.x, r.z)))
	print("TEST tyre rut=", a.soil.height(wheel.x, wheel.y), " crater=", sink, " car=", p.y, " ramp protected")
	main._lobby()
	await get_tree().process_frame


## Test the one-life mode through actual finger events and both end conditions.
func _last_car() -> void:
	Save.state.graphics = "medium"
	Save.state.scheme = "classic"
	Save.state.fps = 60
	Quality.apply_setting()
	for lang in ["ar", "en"]:
		I18n.set_lang(lang)
		main._setup_screen()
		for f in 4:
			await get_tree().process_frame
		await _shot("setup_" + lang)
		assert(Engine.max_fps == 30)
		seed(52025)
		var g := await _start(0, "ghost", 1, "last_car")
		g.set_process(false)
		assert(g.cars.size() == 5 and g.cars.all(func(c): return c.lives == 1))
		var p := g.player
		var h: HUD = g.hud
		assert(Engine.max_fps == 60 and h._btn_drift.visible)
		g.countdown = 0.001
		h._on_touch(0, Vector2(200, 560), true)
		h._drag_stick(Vector2(200, 490))
		g._process(1.0 / 60)
		assert(p.speed > 0 and p.throttle > 0.9)
		for f in 44:
			g._process(1.0 / 60)
		h._on_touch(1, h._btn_drift.position + h._btn_drift.size * 0.5, true)
		h._drag_stick(Vector2(154, 505))
		p.boost_cd = 2.0
		for f in 22:
			g._process(1.0 / 60)
		print("TEST drift slip=%.2f remaining turbo cooldown=%.2f" % [p.slip, p.boost_cd])
		assert(g.drifting and p.slip > 0.32 and p.boost_cd < 1.55)
		p.boost_cd = 0.0
		h.update_hud(g, 0.0)
		for f in 4:
			await get_tree().process_frame
		await _shot("drift_" + lang)
		main._pause()
		for f in 2:
			await get_tree().process_frame
		assert(Engine.max_fps == 15 and not g.drifting and p.throttle == 0)
		main._resume()
		for f in 2:
			await get_tree().process_frame
		assert(Engine.max_fps == 60)
		var hp := p.hp
		g.time = g.fight_start + 56
		g._update_ring(0.1)
		assert(g.safe_radius < g.arena.half and p.hp < hp)
		h.update_hud(g, 0.1)
		for f in 3:
			await get_tree().process_frame
		await _shot("ring_" + lang)
		if lang == "ar":
			g.damage(p, 5000, g.cars[1])
		else:
			for c in g.cars:
				if c != p:
					g.damage(c, 5000, p)
		g._check_end()
		assert(g.state == "ending" and g.result == ("loss" if lang == "ar" else "win"))
		assert(g.cars.all(func(c): return c.respawn_t == 0))
		print("TEST last_car ", lang, " result=", g.result, " drift, pause, ring and elimination OK")
		main._lobby()
		await get_tree().process_frame
	for i in Data.MAPS.size():
		seed(711 + i)
		var g := await _start(i, "ghost", i % 3, "last_car")
		g.set_process(false)
		# Compare the spatial index to an exhaustive scan, including rotated boxes.
		for j in 1000:
			var x := randf_range(-g.arena.half, g.arena.half)
			var z := randf_range(-g.arena.half, g.arena.half)
			var hit := g.hit_obstacle(x, 1.0, z)
			var expected := {}
			for o in g.arena.obstacles:
				if o.h + 0.3 >= 1 and Match.inside_obstacle(o, x, z):
					expected = o
					break
			assert(hit == expected)
		_simulate(g, 165)
		assert(g.result in ["win", "loss"])
		print("TEST last_car simulation ", g.map.id, " result=", g.result, " seconds=", roundi(g.time))
		main._lobby()
		await get_tree().process_frame


## Stress the viewport independently of the desktop's initial window size.
func _tiers() -> void:
	if DisplayServer.get_name() == "headless":
		return
	get_window().borderless = true
	get_window().size = Vector2i(3120, 1440)
	for f in 5:
		await get_tree().process_frame
	Save.state.fps = 60
	I18n.set_lang("ar")
	seed(52025)
	var g := await _start(0, "ghost", 1, "last_car")
	g.set_process(false)
	var win := DisplayServer.window_get_size()
	for tier in ["low", "medium", "high"]:
		Save.state.graphics = tier
		Quality.apply_setting()
		for f in 5:
			await get_tree().process_frame
		var height := roundi(get_viewport().scaling_3d_scale * win.y)
		print("TEST tier=", tier, " window=", win, " rendered height=", height)
		assert(height == mini(Quality.tier.height, win.y))
		await _shot("tier_" + tier)
	Save.state.graphics = "auto"
	Save.state.auto_tier = "medium"
	Quality.apply_setting()
	Quality.fps_now = 37.0
	Quality._judge(2.5)
	assert(Quality.tier_id == "medium")
	Quality._judge(0.5)
	assert(Quality.tier_id == "low")
	print("TEST sustained slowdown switched medium to low")
	main._lobby()
	await get_tree().process_frame


## A repeatable orbit and drive, with real draws at a fixed simulation step.
## --test=mobile --tier=medium --out=...  (use the same viewport and renderer for both builds)
func _mobile() -> void:
	Save.state.graphics = _arg("tier", "medium")
	Quality.apply_setting()
	print("TEST menu cap=", Engine.max_fps)
	for i in Data.MAPS.size():
		if _arg("map", Data.MAPS[i].id) != Data.MAPS[i].id:
			continue
		seed(52025 + i)
		var g := await _start(i, "ghost", 1)
		g.set_process(false)
		g.countdown = 10.0
		var vp := get_viewport()
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
		for f in 30:
			g._process(1.0 / 60)
			await get_tree().process_frame
		g.hud._count.modulate.a = 0
		var tag := "%s_%s" % [g.map.id, Quality.tier_id]
		await _shot(tag + "_start")
		var prims := 0
		var draws := 0
		var gpu := 0.0
		var samples := 120
		g.look_hold(true)
		for f in samples:
			g.look_yaw = TAU * float(f) / samples
			g._snap_camera()
			await get_tree().process_frame
			prims += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
			draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
		print("TEST orbit %s scale=%.2f cap=%d primitives=%d draws=%d GPU_ms=%.2f" % [tag, vp.scaling_3d_scale, Engine.max_fps, prims / samples, draws / samples, gpu / samples])
		g.look_yaw = 0
		g.look_hold(false)
		g._snap_camera()
		g.countdown = 0.001
		g.hud._keys[KEY_W] = true
		g.hud._keys[KEY_SPACE] = true
		var cpu := PackedFloat32Array()
		for f in 240:
			g.hud._keys[KEY_A] = f >= 95 and f < 135
			var start := Time.get_ticks_usec()
			g._process(1.0 / 60)
			cpu.append((Time.get_ticks_usec() - start) / 1000.0)
			await get_tree().process_frame
			if f == 90:
				await _shot(tag + "_drive")
		cpu.sort()
		print("TEST drive %s match CPU ms median=%.3f p95=%.3f" % [tag, cpu[120], cpu[227]])
		main._lobby()
		await get_tree().process_frame


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [out, name])
	print("TEST shot ", name)


func _start(map_i: int, car := "ghost", diff := 1, mode := "deathmatch") -> Match:
	main._start_match({"car": Data.car(car), "upgrades": {}, "map": Data.MAPS[map_i], "diff": Data.DIFFICULTY[diff], "mode": mode})
	while main.game == null or not main.game.running:
		await get_tree().process_frame
	return main.game


## Runs the match logic quickly: the player is driven by the same AI as everyone else.
func _simulate(g: Match, seconds: float) -> void:
	if g.player.ai.is_empty():
		g.player.ai = {"target": null, "retarget": 0.0, "stuck": 0.0, "reverse_t": 0.0, "rocket_t": 2.0, "strafe": 1.0, "special_t": 3.0}
	var steps := int(seconds * 30)
	for i in steps:
		if not g.running:
			break
		g._think(g.player, 1.0 / 30)
		g._process(1.0 / 30)
		if g.state == "ending":
			break
		if g.player.respawn_t <= 0 and not g.player.alive and g.player.lives == 0:
			break


## Drives a car at full throttle at the first ramp of each map and reports the jump; then across a hill.
func _jump() -> void:
	for i in Data.MAPS.size():
		var g := await _start(i, "toxic", 1)
		g.running = false
		var p := g.player
		print("TEST %s: %d ramps, %d hills" % [g.map.id, g.arena.ramps.size(), g.arena.hills.size()])
		if g.arena.ramps.is_empty():
			main._lobby()
			await get_tree().process_frame
			continue
		var r: Dictionary = g.arena.ramps[0]
		p.x = r.x - r.fx * 30
		p.z = r.z - r.fz * 30
		p.heading = atan2(r.fx, r.fz)
		p.speed = 0
		p.y = 0
		var max_y := 0.0
		var air_t := 0.0
		var took_off := Vector2.ZERO
		var landed := Vector2.ZERO
		for k in 360:
			p.throttle = 1.0
			p.steer = 0.0
			var was := p.air
			g._drive(p, 1.0 / 60.0)
			if p.air and not was:
				took_off = Vector2(p.x, p.z)
			if was and not p.air and landed == Vector2.ZERO:
				landed = Vector2(p.x, p.z)
			if p.air:
				air_t += 1.0 / 60.0
			max_y = max(max_y, p.y)
		print("TEST jump %s: speed %.1f max_y %.2f air %.2fs distance %.1f m" % [g.map.id, p.speed, max_y, air_t, took_off.distance_to(landed)])
		assert(air_t > 0.1 and landed != Vector2.ZERO)
		# a hill: drive across the first one
		if g.arena.hills.size():
			var h: Dictionary = g.arena.hills[0]
			# Approach within the hill's reserved area, clear of unrelated nearby cover.
			p.x = h.x - h.s * 1.3
			p.z = h.z
			p.heading = PI / 2
			p.speed = 10
			p.air = false
			p.y = g.arena.height_at(p.x, p.z)
			var top := 0.0
			var pitch := 0.0
			for k in 240:
				p.throttle = 0.5
				p.steer = 0.0
				g._drive(p, 1.0 / 60.0)
				top = max(top, p.y)
				pitch = max(pitch, abs(p.tilt.x))
			print("TEST hill %s: height %.2f, max %.2f, pitch %.1f deg" % [g.map.id, h.h, top, rad_to_deg(pitch)])
			assert(top > h.h * 0.9 and pitch > 0.01)
		main._lobby()
		await get_tree().process_frame


## Every map from the driver's seat and from above, without playing it.
func _arenas() -> void:
	var only := _arg("map", "")
	for i in Data.MAPS.size():
		if only != "" and Data.MAPS[i].id != only:
			continue
		var t0 := Time.get_ticks_msec()
		print("TEST starting ", Data.MAPS[i].id)
		var g := await _start(i, "toxic", 1)
		print("TEST built in %d ms" % (Time.get_ticks_msec() - t0))
		t0 = Time.get_ticks_msec()
		for f in 12:
			await get_tree().process_frame
		print("TEST 12 frames in %d ms" % (Time.get_ticks_msec() - t0))
		await _shot("arena_%s_0" % g.map.id)
		g.running = false
		var h: float = g.arena.half
		for v in [[Vector3(h * 0.95, 34, h * 0.95), Vector3(0, 0, 0)], [Vector3(-h * 0.2, 9, h * 0.35), Vector3(h * 0.6, 4, -h * 0.9)]]:
			g.camera.global_position = v[0]
			g.camera.look_at(v[1])
			for f in 6:
				await get_tree().process_frame
			await _shot("arena_%s_%d" % [g.map.id, [1, 2][int(v[0].y < 20)]])
		# a jump ramp from its run-up, and a wreck pile up close
		if g.arena.ramps.size():
			var r: Dictionary = g.arena.ramps[0]
			g.camera.global_position = Vector3(r.x - r.fx * 13, 3.2, r.z - r.fz * 13)
			g.camera.look_at(Vector3(r.x + r.fx * 4, 1.0, r.z + r.fz * 4))
			for f in 6:
				await get_tree().process_frame
			await _shot("arena_%s_3" % g.map.id)
		if g.arena.wreck_spots.size():
			var w: Vector3 = g.arena.wreck_spots[0]
			g.camera.global_position = w * 0.82 + Vector3(0, 5, 0)
			g.camera.look_at(w + Vector3(0, 2, 0))
			for f in 6:
				await get_tree().process_frame
			await _shot("arena_%s_4" % g.map.id)
		main._lobby()
		await get_tree().process_frame


## Writes each tracked car's vertices (model space) and triangles to <out>/<id>.bin, for measuring the tracks.
func _dumpmesh() -> void:
	for id in Data.CARS.map(func(c): return c.id):
		var model: Node3D = load("res://assets/cars/%s.glb" % id).instantiate()
		var f := FileAccess.open("%s/%s.bin" % [out, id], FileAccess.WRITE)
		for mi_ in model.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = mi_
			var xf := Car._root_xf(mi, model)
			for si in mi.mesh.get_surface_count():
				var arr: Array = mi.mesh.surface_get_arrays(si)
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] else PackedInt32Array(range(v.size()))
				f.store_32(v.size())
				f.store_32(idx.size())
				for p in v:
					var q := xf * p
					f.store_float(q.x); f.store_float(q.y); f.store_float(q.z)
				for i in idx:
					f.store_32(i)
		f.close()
		print("TEST dumped ", id)
		model.free()


## Record one vehicle. Pass --car=<id> to audition a different engine.
func _soundcheck() -> void:
	# Capture the actual in-engine mix, including the limiter and gearbox transitions.
	var rec := AudioEffectRecord.new()
	rec.format = AudioStreamWAV.FORMAT_16_BITS
	AudioServer.add_bus_effect(0, rec)
	Engine.max_fps = 60
	Sfx.engine_start(_arg("car", "ghost"))
	rec.set_recording_active(true)
	var t := 0.0
	var gears := 1
	var drift := false
	while t < 8.0:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		var throttle := 0.0
		var speed := 0.0
		if t > 0.7 and t < 4.0:
			speed = (t - 0.7) / 3.3
			throttle = 1
		elif t >= 4.0 and t < 5.4:
			speed = 1.0 - 0.24 * (t - 4.0)
			throttle = 0.52
		elif t >= 5.4:
			speed = maxf(0.0, 0.664 - 0.5 * (t - 5.4))
			throttle = -0.8 if speed > 0 else 0.0
		var slip := smoothstep(4.0, 4.3, t) * (1.0 - smoothstep(5.0, 5.4, t)) * 0.6
		Sfx.engine_set(throttle, speed, dt, slip)
		gears = maxi(gears, Sfx._gear)
		drift = drift or (slip > 0.5 and Sfx._scrub.playing)
	rec.set_recording_active(false)
	var wav := rec.get_recording()
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	assert(wav != null and wav.get_length() > 5 and drift and gears > 2)
	var saved := wav.save_to_wav(out + "/engine.wav")
	assert(saved == OK)
	Sfx.engine_set(-1.0, -0.4, 0.1)
	assert(Sfx._gear == 1)
	Sfx.engine_stop()
	assert(not Sfx._scrub.playing and not Sfx._gear_hit.playing)
	print("TEST captured idle, gear changes, sliding and braking. Gears=", gears, " seconds=", wav.get_length())


func _engines() -> void:
	for c in Data.CARS:
		Sfx.engine_start(c.id)
		assert(Sfx.ENGINE_CLASS.has(c.id) and Sfx.ENGINE_TUNE.has(c.id))
		assert(Sfx._scrub.stream.loop and not Sfx._gear_hit.stream.loop)
		var sp := 0.0
		var log := []
		var shifted := false
		for i in 360:   # 6 s at 60 fps
			var t := i / 60.0
			var th := 1.0 if t > 0.5 and t < 4.5 else 0.0
			sp = clamp(sp + (0.28 if th > 0 else -0.35) / 60.0, 0.0, 1.0)
			Sfx.engine_set(th, sp, 1.0 / 60.0)
			shifted = shifted or Sfx._gear_hit.playing
			if i % 60 == 30:
				var live := Sfx._engine_layers.filter(func(p): return p.playing and not p.stream_paused).size()
				assert(live > 0 and live <= 3)
				if i == 30 or Sfx._engine_class == "tank":
					assert(live == 1)
				log.append("%.1fs g%d %d voices" % [t, Sfx._gear, live])
		assert(shifted == (Sfx._engine_class != "tank"))
		for i in 30:
			Sfx.engine_set(1.0, 0.75, 1.0 / 30.0, 0.9, true)
		assert(not Sfx._scrub.playing)
		Sfx.engine_set(-1.0, -0.25, 1.0 / 30.0)
		assert(Sfx._gear == 1)
		print("TEST engine %s (%s): %s" % [c.id, Sfx._engine_class, ", ".join(log)])
		Sfx.engine_stop()
		assert(Sfx._engine_layers.all(func(p): return not p.playing))
		assert(not Sfx._near.playing and not Sfx._scrub.playing and not Sfx._gear_hit.playing)


## The end-of-match screen: a win with the player as MVP, then a loss with a bot as MVP (in Arabic).
func _victory() -> void:
	Save.state.player_name = "Hussain"
	for lang in ["en", "ar"]:
		Save.state.lang = lang
		I18n.set_lang(lang)
		var g := await _start(0, "wraith" if lang == "en" else "ghost", 1)
		_simulate(g, 25)
		for f in 5:
			await get_tree().process_frame
		g.player.kills = 4
		g.player.dmg_dealt = 812
		if lang == "en":
			g.result = "win"
			g.state = "ending"
			g._victory(I18n.t("VICTORY"), true, g.player)
		else:
			var bot: Car = g.cars.filter(func(c): return c != g.player)[0]
			bot.kills = 3
			bot.dmg_dealt = 640
			g.result = "loss"
			g.state = "ending"
			g._victory(I18n.t("DEFEAT"), false, bot)
		for s in [0.25, 0.7, 1.6, 3.0]:
			await get_tree().create_timer(s - (0.0 if s == 0.25 else 0.0)).timeout
			await _shot("victory_%s_%.1f" % [lang, s])
		await get_tree().create_timer(3.5).timeout
		print("TEST victory %s state=%s screen=%s" % [lang, g.state if is_instance_valid(g) else "freed", main.get("screen")])
		main._lobby()
		await get_tree().process_frame
	Save.state.lang = "en"
	I18n.set_lang("en")


func _matches() -> void:
	for i in Data.MAPS.size():
		var g := await _start(i, Data.CARS[(i * 2) % Data.CARS.size()].id, i % 3)
		var t0 := Time.get_ticks_msec()
		_simulate(g, 70)
		print("TEST map=%s cars=%d alive=%d kills=%s state=%s bullets=%d rockets=%d sim_ms=%d" % [g.map.id, g.cars.size(),
			g.cars.filter(func(c): return c.alive).size(), str(g.cars.map(func(c): return c.kills)), g.state, g.bullets.size(), g.rockets.size(), Time.get_ticks_msec() - t0])
		var mid: String = g.map.id
		for f in 20:
			await get_tree().process_frame
		await _shot("match_" + mid)
		main._lobby()
		await get_tree().process_frame
	var sv := await _start(1, "titan", 1, "survival")
	_simulate(sv, 90)
	print("TEST survival wave=%d cars=%d state=%s" % [sv.wave, sv.cars.size(), sv.state])
	main._lobby()
	await get_tree().process_frame


func _shots() -> void:
	await get_tree().create_timer(0.5).timeout
	await _shot("1_lobby")
	main._garage()
	await get_tree().process_frame
	await _shot("2_garage")
	Save.state.lang = "ar"
	I18n.set_lang("ar")
	main._settings()
	await get_tree().process_frame
	await _shot("3_settings_ar")
	main._lobby()
	await get_tree().process_frame
	await _shot("4_lobby_ar")
	main._controls_editor()
	await get_tree().process_frame
	await _shot("4b_controls_ar")
	main._workshop()
	await get_tree().process_frame
	await _shot("4c_workshop_ar")
	main._garage()
	await get_tree().process_frame
	await _shot("4d_garage_ar")
	Save.state.lang = "en"
	I18n.set_lang("en")
	main._setup_screen()
	await get_tree().process_frame
	await _shot("5_setup")
	var g := await _start(0, "toxic", 1)
	for f in 10:
		await get_tree().process_frame
	await _shot("6_countdown")
	_simulate(g, 8)
	for f in 30:
		await get_tree().process_frame
	await _shot("7_fight")
	g._add_strike(g.player.x + 4, g.player.z + 6, 6.5, 0.4, 0)
	g._spawn_drop()
	for f in 40:
		await get_tree().process_frame
	await _shot("8_strike_drop")
	g.explode(g.player.x + 10 * sin(g.player.heading), g.player.z + 10 * cos(g.player.heading), 6, 0, null, 1.6)
	for f in 12:
		await get_tree().process_frame
	await _shot("9_explosion")
	g.cam_mode = "far"
	for f in 30:
		await get_tree().process_frame
	await _shot("10_far")
	g.camera.global_position = Vector3(0, 30, g.arena.half * 0.95)
	g.camera.look_at(Vector3(0, 25, -g.arena.half - 60))
	g.running = false
	for f in 3:
		await get_tree().process_frame
	await _shot("11_skyline")


## Frame time with the full scene, no simulation shortcuts.
func _bench() -> void:
	var g := await _start(1, "colossus", 2)
	_simulate(g, 5)
	var t0 := Time.get_ticks_usec()
	var frames := 0
	while frames < 120:
		await get_tree().process_frame
		frames += 1
	print("TEST bench avg frame ms=%.1f draw_calls=%d prims=%d" % [(Time.get_ticks_usec() - t0) / 1000.0 / frames,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])


## Close-ups of the explosions and fire, frozen at a few moments.
func _fx() -> void:
	var g := await _start(2, "ghost", 0)
	g.running = false
	for c in g.cars:
		c.visible = false
	var p := Vector3(g.player.x, 0, g.player.z)       # spawn points are kept clear of cover
	var right := g.player.forward().cross(Vector3.UP)
	g.camera.global_position = p + g.player.forward() * 26 + Vector3.UP * 6
	g.camera.look_at(p + Vector3.UP * 5)
	var fire := g.fx.flame_emitter(1.6, 4)
	fire.global_position = p - right * 9
	fire.emitting = true
	g.fx.explosion(p, 0.8, "rocket")
	g.fx.explosion(p + right * 10, 1.8, "car")
	for t in [0.25, 0.6, 1.2, 2.5]:
		await get_tree().create_timer(t - (0.0 if t == 0.25 else [0.25, 0.6, 1.2, 2.5][[0.25, 0.6, 1.2, 2.5].find(t) - 1])).timeout
		await _shot("fx_%.2f" % t)


func _coords() -> void:
	var g := await _start(0, "ghost", 0)
	await get_tree().create_timer(0.3).timeout
	var vp := get_viewport()
	var wp := Vector3(g.player.x, 1, g.player.z)
	print("TEST window=", DisplayServer.window_get_size(), " visible_rect=", vp.get_visible_rect().size, " hud_root=", main.hud._root.size,
		" final=", vp.get_final_transform(), " unproject=", g.camera.unproject_position(wp))


# ---------- multiplayer: run one host and one client on this machine ----------

func _arg(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % k):
			return a.substr(k.length() + 3)
	return d


## Both sides drive with the bot brain. Clients must not fire abilities directly: they go through the host.
func _autodrive(g: Match) -> void:
	var p := g.player
	if p.ai.is_empty():
		p.ai = {"target": null, "retarget": 0.0, "stuck": 0.0, "reverse_t": 0.0, "rocket_t": 2.0, "strafe": 1.0, "special_t": 999.0}
	var t := 0.0
	var sp_t := 6.0
	while is_instance_valid(g) and g.running:
		await get_tree().process_frame
		if not is_instance_valid(g):
			return
		var dt := get_process_delta_time()
		t += dt
		if g.state == "fight" and p.alive:
			p.ai.special_t = 999.0
			p.ai.rocket_t = 999.0
			g._think(p, dt)
			sp_t -= dt
			if sp_t <= 0:
				sp_t = 5.0
				g.player_special()
				g.player_rocket()


func _wait(cond: Callable, secs: float) -> bool:
	var t := 0.0
	while not cond.call() and t < secs:
		await get_tree().process_frame
		t += get_process_delta_time()
	return cond.call()


func _net_host() -> void:
	Engine.max_fps = 60
	Save.state.player_name = "Host"
	Net.host()
	Net.set_room("mode", _arg("mode", "deathmatch"))
	Net.set_room("bots", int(_arg("bots", "2")))
	Net.set_room("map", int(_arg("map", "0")))
	var n := int(_arg("players", "2"))
	print("TEST host open, ips=", Net.local_ips())
	if not await _wait(func(): return Net.lobby.players.size() >= n and Net.all_ready(), 40.0):
		print("TEST FAIL nobody joined: ", Net.lobby.players.size())
		return
	print("TEST host starting with ", Net.lobby.players.map(func(p): return p.name))
	Net.start()
	await _wait(func(): return main.game != null and is_instance_valid(main.game) and main.game.state == "fight", 30.0)
	var g: Match = main.game
	print("TEST host fight started, cars=", g.cars.size())
	g.finished.connect(func(r): print("TEST host finished t=%.1f fs=%.1f mvp=%s " % [g.time, g.fight_start, g.mvp.label() if g.mvp else "-"], r.result, " ", r.get("ranking", []), " alive=", g.cars.map(func(c): return [c.alive, c.lives, c.respawn_t])))
	_autodrive(g)
	await get_tree().create_timer(float(_arg("secs", "40"))).timeout
	if is_instance_valid(g) and g.running and g.state == "fight":
		g.fight_start -= Match.TIME_LIMIT   # call time
	await _wait(func(): return not is_instance_valid(g) or not g.running, 15.0)
	print("TEST host done result=", main._current)
	await get_tree().create_timer(2.0).timeout


func _net_join() -> void:
	Engine.max_fps = 60
	Save.state.player_name = "Guest"
	main._mp_home()
	var found := await _wait(func(): return not Net.rooms.is_empty(), 6.0)
	print("TEST rooms found by discovery: ", Net.rooms.keys() if found else "none")
	Net.join(_arg("ip", "127.0.0.1"))
	if not await _wait(func(): return not Net.lobby.is_empty(), 10.0):
		print("TEST FAIL could not join")
		return
	print("TEST joined room with ", Net.lobby.players.map(func(p): return p.name))
	await get_tree().create_timer(1.0).timeout
	await _shot("n1_room")
	Net.set_me({"car": "venom", "ready": true})
	if not await _wait(func(): return main.game != null, 20.0):
		print("TEST FAIL match never started")
		return
	var g: Match = main.game
	await _wait(func(): return not is_instance_valid(g) or g.state == "fight", 20.0)
	print("TEST client fight, cars=", g.cars.size(), " me=", g.player.label(), " nid=", g.player.nid)
	var f0 := Engine.get_process_frames()
	var t0 := Time.get_ticks_msec()
	get_tree().create_timer(1.0).timeout.connect(func(): print("TEST client fps≈", (Engine.get_process_frames() - f0) * 1000.0 / max(1, Time.get_ticks_msec() - t0)))
	_autodrive(g)
	if DisplayServer.get_name() != "headless" and _arg("quickshots", "") != "":
		for i in 3:   # software rendering here is very slow: grab a few frames and stop
			for f in 4:
				await get_tree().process_frame
			await _shot("n_live_%d" % i)
		return
	var errs: Array = []
	Net.session_over.connect(func(r): print("TEST session over: ", r))
	g.finished.connect(func(r): print("TEST client finished: mvp=", g.mvp.label() if g.mvp else "-", " ", r.result, " ", r.get("ranking", [])))
	for i in 6:
		await get_tree().create_timer(5.0).timeout
		print("TEST client tick valid=", is_instance_valid(g), " running=", g.running if is_instance_valid(g) else "-", " state=", g.state if is_instance_valid(g) else "-", " game=", main.game)
		if not is_instance_valid(g) or not g.running:
			break
		await _shot("n%d_fight" % (i + 2))
		if not g._snaps.is_empty():
			var v: PackedFloat32Array = g._snaps[-1][1].get(g.player.nid, PackedFloat32Array())
			if not v.is_empty() and g.player.alive:
				errs.append(Vector2(v[1] - g.player.x, v[2] - g.player.z).length())
		print("TEST client t=%.0f snaps=%d rockets=%d kills=%s rtt=%.0fms" % [g.time, g._snaps.size(), g.rockets.size(), str(g.cars.map(func(c): return c.kills)), Net.rtt * 1000])
	print("TEST own-car gap to host snapshot (m): ", errs)
	print("TEST client events: ", Net.event_counts)
	await _wait(func(): return not is_instance_valid(g) or not g.running, 60.0)
	await get_tree().create_timer(1.0).timeout
	await _shot("n9_results")
	print("TEST client done screen=", main._current)


## The multiplayer screens, filled with made-up rooms and players.
func _mpshots() -> void:
	await get_tree().create_timer(0.5).timeout
	Save.state.player_name = ""
	main._ask_name(main._mp_home)
	await get_tree().process_frame
	await _shot("m1_name")
	Save.state.player_name = "Hussain"
	main._mp_home()
	Net.rooms = {"192.168.1.20": {"g": "ironmetal", "p": Net.PROTO, "name": "Abood", "mode": "team", "map": 2, "n": 3, "max": 9, "open": true, "seen": Time.get_ticks_msec() + 99999},
		"192.168.1.31": {"g": "ironmetal", "p": Net.PROTO, "name": "Sami", "mode": "deathmatch", "map": 0, "n": 9, "max": 9, "open": true, "seen": Time.get_ticks_msec() + 99999},
		"192.168.1.40": {"g": "ironmetal", "p": 0, "name": "Old phone", "mode": "survival", "map": 1, "n": 1, "max": 9, "open": true, "seen": Time.get_ticks_msec() + 99999}}
	main._mp_home()
	await get_tree().process_frame
	await _shot("m2_home")
	Net.host()
	Net.lobby.players.append({"peer": 5, "id": "x", "name": "Abood", "color": "62e07a", "team": 2, "car": "rex", "ups": {}, "ready": true})
	Net.lobby.players.append({"peer": 6, "id": "y", "name": "سامي", "color": "5cc8ff", "team": 1, "car": "titan", "ups": {}, "ready": false})
	Net.set_room("mode", "team")
	main._mp_room()
	await get_tree().process_frame
	await _shot("m3_room_host")
	Save.state.lang = "ar"
	I18n.set_lang("ar")
	main._mp_room()
	await get_tree().process_frame
	await _shot("m4_room_ar")
	Save.state.lang = "en"
	I18n.set_lang("en")
	main._last_cfg = {"map": Data.MAPS[2], "diff": Data.DIFFICULTY[1], "mode": "team", "car": Data.car("ghost")}
	var rk := [{"name": "Hussain", "kills": 6, "team": 1, "human": true, "me": true, "car": "WASTELAND GHOST"},
		{"name": "Abood", "kills": 4, "team": 2, "human": true, "me": false, "car": "REX"},
		{"name": "TITAN", "kills": 2, "team": 1, "human": false, "me": false, "car": "TITAN"},
		{"name": "سامي", "kills": 1, "team": 2, "human": true, "me": false, "car": "TITAN"}]
	main._on_finished({"result": "win", "mode": "team", "kills": 6, "time": 140.0, "stats": {"bonus": [], "wave": 0, "kills": 6, "rocket_kills": 2, "barrels": 0, "airdrops": 0, "bounty": 0, "streak_max": 2}, "ranking": rk, "net": true})
	await get_tree().process_frame
	await _shot("m5_results")
	Net.leave()


## Frames of the opening, stepped by hand so slow rendering here doesn't skip moments.
func _intro() -> void:
	await get_tree().process_frame
	var it: Intro = main.get_node("Intro")
	it.set_process(false)
	var t := 0.0
	for at in [0.8, 1.4, 2.1, 2.5, 2.65, 2.85, 3.2, 3.5, 4.4, 5.2]:
		while t < at:
			it._process(1.0 / 30.0)
			t += 1.0 / 30.0
		await get_tree().process_frame
		await _shot("intro_%.1f" % at)


func _profile_shots() -> void:
	await get_tree().create_timer(0.5).timeout
	Save.state.player_name = "Hussain"
	Profile.set_avatar_from(ProjectSettings.globalize_path("res://assets/ui/icon.png"))
	for lv in [3, 14, 27, 52]:
		Save.state.xp = Profile.xp_at(lv) + Profile.step(lv) / 3
		main._lobby()
		for f in 6:
			await get_tree().process_frame
		await _shot("p_lobby_%d" % lv)
	main._profile()
	for f in 6:
		await get_tree().process_frame
	await _shot("p_profile")
	Save.state.lang = "ar"
	I18n.set_lang("ar")
	main._profile()
	for f in 6:
		await get_tree().process_frame
	await _shot("p_profile_ar")
	Save.state.lang = "en"
	I18n.set_lang("en")
	main._confirm_exit()
	await get_tree().process_frame
	await _shot("p_exit")


func _lobby3d() -> void:
	await get_tree().create_timer(0.5).timeout
	var sr: Showroom = main.showroom
	for i in 4:
		sr._yaw = 0.55 + i * PI / 2
		sr._idle = 0.0
		sr._place_cam()
		for f in 30:
			await get_tree().process_frame
		await _shot("l3d_%d" % i)
	sr._pitch = 0.5
	sr._place_cam()
	for f in 10:
		await get_tree().process_frame
	await _shot("l3d_high")
	main._garage()
	for f in 10:
		await get_tree().process_frame
	await _shot("l3d_garage")


func _results() -> void:
	await get_tree().create_timer(0.5).timeout
	main._last_cfg = {"map": Data.MAPS[0], "diff": Data.DIFFICULTY[0], "mode": "deathmatch", "car": Data.car("rex")}
	var b := [{"label": "First blood", "pts": 25}, {"label": "Double wreck", "pts": 40}, {"label": "Crown claimed", "pts": 100}, {"label": "Double wreck", "pts": 40}, {"label": "Triple wreck", "pts": 80}]
	Save.state.xp = Profile.xp_at(2) - 50
	main._on_finished({"result": "win", "mode": "deathmatch", "kills": 6, "time": 84.0, "stats": {"bonus": b, "wave": 0, "kills": 6, "rocket_kills": 2, "barrels": 0, "airdrops": 0, "bounty": 1, "streak_max": 3}, "ranking": [], "net": false})
	for f in 6:
		await get_tree().process_frame
	await _shot("r_results")
	main._lobby()
	for f in 6:
		await get_tree().process_frame
	await _shot("r_lobby")


func _offers_shots() -> void:
	await get_tree().create_timer(0.5).timeout
	await _shot("o1_lobby")
	main._garage_pick = "wraith"
	main._garage_view()
	for f in 8:
		await get_tree().process_frame
	await _shot("o2_garage")
	main._offers()
	for f in 4:
		await get_tree().process_frame
	await _shot("o3_offers")
	main._offer_view(Data.OFFERS[0])
	var sr: Showroom = main.showroom
	for i in 4:
		for f in 3:
			sr._fireworks._process(0.4)
			await get_tree().process_frame
		await _shot("o4_view_%d" % i)
	main._lobby()
	for f in 4:
		await get_tree().process_frame
	await _shot("o5_back")


func _wraith() -> void:
	var g := await _start(2, "wraith", 1)
	g.player.ai = {"target": null, "retarget": 0.0, "stuck": 0.0, "reverse_t": 0.0, "rocket_t": 2.0, "strafe": 1.0, "special_t": 1.0}
	var phases := 0
	for i in 40:
		_simulate(g, 1.0)
		if g.player.special_on == "phase":
			phases += 1
		if g.player.special_cd <= 0 and g.player.alive and g.state == "fight":
			g.use_special(g.player)
	print("TEST wraith kills=%d phases_seen=%d hp=%d state=%s" % [g.player.kills, phases, g.player.hp, g.state])
	for f in 10:
		await get_tree().process_frame
	await _shot("w_fight")


## Every car with its wheels cut out: close side and three-quarter views while rolling and steering.
func _wheels() -> void:
	var g := await _start(2, "ghost", 0)
	g.running = false
	g.arena.visible = false
	for n in g.get_children():
		if n is GPUParticles3D or n is MeshInstance3D or n is MultiMeshInstance3D:
			n.visible = false
	for c in g.cars:
		c.visible = false
	var ids := ["titan", "reaper"] if OS.get_cmdline_user_args().has("--tracked") else ["ghost", "venom", "toxic", "megalodon", "siren", "rex", "colossus", "wraith", "titan"]
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.5, 0)
	g.add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.32, 0.34, 0.38)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.7, 0.72)
	env.environment = e
	g.add_child(env)
	for id in ids:
		var c := Car.new()
		c.data = Data.car(id)
		g.add_child(c)
		c.setup(c.data, load("res://assets/cars/%s.glb" % id))
		c.rotation.y = PI / 2
		for v in 2:
			var d: float = c.dims.z * 1.25
			if v == 0:
				g.camera.global_position = Vector3(0, c.dims.y * 0.5, d)
			else:
				g.camera.global_position = Vector3(d * 0.7, c.dims.y * 0.9, d * 0.8)
			g.camera.look_at(Vector3(0, c.dims.y * 0.4, 0))
			for f in 4:
				c.animate(1.0 / 30.0, 9.0, 0.9 if v == 1 else 0.0)
				await get_tree().process_frame
			await _shot("wh_%s_%d" % [id, v])
		c.queue_free()
		await get_tree().process_frame
	var t0 := Time.get_ticks_usec()
	Car._split.clear()
	for id in ids:
		var c := Car.new()
		c.data = Data.car(id)
		c.setup(c.data, load("res://assets/cars/%s.glb" % id))
		c.free()
	print("TEST cutting all cars took %d ms" % ((Time.get_ticks_usec() - t0) / 1000))


## Per map: what one gameplay frame draws (from the player's camera) and what the match logic costs on the CPU.
func _perf() -> void:
	var only := _arg("map", "")
	Save.state.graphics = _arg("tier", "high")
	Quality.apply_setting()
	for i in Data.MAPS.size():
		if only != "" and Data.MAPS[i].id != only:
			continue
		var g := await _start(i, "toxic", 1)
		_simulate(g, 4)
		for f in 20:
			await get_tree().process_frame
		var lights := 0
		var meshes := 0
		var parts := 0
		var stack: Array = [g]
		while stack.size():
			var n: Node = stack.pop_back()
			if n is Light3D and n.visible: lights += 1
			if n is MeshInstance3D or n is MultiMeshInstance3D: meshes += 1
			if n is GPUParticles3D or n is CPUParticles3D: parts += 1
			stack.append_array(n.get_children())
		var tally := {}
		stack = [g]
		while stack.size():
			var n: Node = stack.pop_back()
			stack.append_array(n.get_children())
			var mesh: Mesh = null
			var mult := 1
			if n is MeshInstance3D: mesh = n.mesh
			elif n is MultiMeshInstance3D and n.multimesh:
				mesh = n.multimesh.mesh
				mult = n.multimesh.visible_instance_count if n.multimesh.visible_instance_count >= 0 else n.multimesh.instance_count
			if mesh == null or not n.is_visible_in_tree(): continue
			var tris := 0
			for si in mesh.get_surface_count():
				var a := mesh.surface_get_arrays(si)
				var idx = a[Mesh.ARRAY_INDEX]
				tris += (idx.size() if idx != null else a[Mesh.ARRAY_VERTEX].size()) / 3
			var key := "%s/%s" % [n.get_parent().name, n.name] if not (n.owner is Car or n.get_parent() is Car) else "car"
			var o: Node = n
			while o != null and not (o is Car): o = o.get_parent()
			if o != null: key = "car:" + o.data.id
			var sh := "S" if n.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else "-"
			key += "[" + sh + "]"
			tally[key] = tally.get(key, 0) + tris * mult
		var keys := tally.keys()
		keys.sort_custom(func(a, b): return tally[a] > tally[b])
		for k in keys.slice(0, 18):
			print("TEST   %8d %s" % [tally[k], k])
		var groups := {"wrecks": [], "cars": [], "buildings": [], "particles": []}
		stack = [g]
		while stack.size():
			var n: Node = stack.pop_back()
			stack.append_array(n.get_children())
			if n is MultiMeshInstance3D and n.material_override == Arena._wreck_mat: groups.wrecks.append(n)
			elif n is Car: groups.cars.append(n)
			elif n is GPUParticles3D or n is CPUParticles3D: groups.particles.append(n)
			elif n.is_in_group("skyline"): groups.buildings.append(n)
		var base := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		for gk in groups:
			for n in groups[gk]: n.visible = false
			for f in 4: await get_tree().process_frame
			var now := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
			var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			print("TEST   hiding %s (%d nodes): prims %d -> %d  draws now %d" % [gk, groups[gk].size(), base, now, dc])
			for n in groups[gk]: n.visible = true
			for f in 4: await get_tree().process_frame
		for th in [1.5, 4.0, 8.0, 16.0]:
			get_viewport().mesh_lod_threshold = th
			for f in 4: await get_tree().process_frame
			print("TEST   lod threshold %.1f: prims %d" % [th, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		get_viewport().mesh_lod_threshold = 1.5
		var t0 := Time.get_ticks_usec()
		for k in 60:
			g._process(1.0 / 60)
		var cpu := (Time.get_ticks_usec() - t0) / 60.0 / 1000.0
		print("TEST perf %s draws=%d objs=%d prims=%d lights=%d meshes=%d particles=%d match_cpu_ms=%.2f" % [g.map.id,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			lights, meshes, parts, cpu])
		main._lobby()
		await get_tree().process_frame


## An enemy parked in front of the player: the lock reticle, auto fire and damage numbers.
func _lockon() -> void:
	seed(52025)
	var g := await _start(0, "toxic", 1)
	g.set_process(false)
	g.countdown = 0.001
	var p := g.player
	var e: Car = g.cars.filter(func(c): return c != p)[0]
	for c in g.cars:
		c.human = true
		if c != p and c != e:
			c.hide_t = 10.0
	# Use the clear approach to a ramp and put a test wall between the two cars.
	var ramp: Dictionary = g.arena.ramps[0]
	p.x = ramp.x - ramp.fx * 28
	p.z = ramp.z - ramp.fz * 28
	p.heading = atan2(ramp.fx, ramp.fz)
	e.x = p.x + ramp.fx * 18
	e.z = p.z + ramp.fz * 18
	e.heading = p.heading
	g._snap_camera()
	for f in 50:
		g._process(1.0 / 60)
		await get_tree().process_frame
	assert(p.lock == e and p.firing and e.hp < e.max_hp)
	print("TEST lock=%s firing=%s enemy_hp=%.0f/%.0f numbers=%d" % [p.lock.data.name if p.lock else "none", p.firing, e.hp, e.max_hp, g.hud._numbers.get_child_count()])
	await _shot("lockon")
	var wall := {"kind": "box", "hw": 2.0, "hd": 2.0, "h": 6.0, "x": (p.x + e.x) * 0.5, "z": (p.z + e.z) * 0.5}
	g.arena.obstacles.append(wall)
	g.arena._index_cover()
	g._update_lock(p)
	assert(p.lock == null)
	wall.dead = true
	g._update_lock(p)
	assert(p.lock == e)
	print("TEST cover broke lock, cleared cover restored lock")

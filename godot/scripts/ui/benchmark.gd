extends Control
## Three fresh runs of the same seeded fight. No rewards, match history or settings writes.
signal closed

const LEVELS := ["low", "medium", "high"]
const WARMUP := 1.8
const SAMPLE := 4.8
var results: Array[Dictionary] = []
var recommendation := {}
var game: Match
var _title: Label
var _stats: Label
var _bar: ProgressBar
var _overlay: PanelContainer
var _start := 0
var _last := 0
var _cpu_start := -1.0
var _sampling := false
var _measured := 0.0
var _total_gpu := 0.0
var _render_cpu := 0.0
var _total_step := 0.0
var _gpu_count := 0
var _frames := PackedFloat32Array()
var _burst := 0
var _closed := false
var _android_process
var _android_debug
var _battery
var _power
var _next_sensor := 0.0
var _current_sum := 0.0
var _current_samples := 0
var _thermal := -1


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	set_process(false)
	if OS.has_feature("android") and Engine.has_singleton("JavaClassWrapper"):
		var wrapper = Engine.get_singleton("JavaClassWrapper")
		_android_process = wrapper.wrap("android.os.Process")
		_android_debug = wrapper.wrap("android.os.Debug")
		if Engine.has_singleton("AndroidRuntime"):
			var runtime = Engine.get_singleton("AndroidRuntime")
			var activity = runtime.getActivity()
			if activity:
				_battery = activity.getSystemService("batterymanager")
				var sdk := OS.get_version_alias().get_slice("SDK ", 1).get_slice(" ", 0).to_int()
				if sdk >= 29:
					_power = activity.getSystemService("power")
	_overlay = UI.panel(0.91)
	_overlay.set_anchors_and_offsets_preset(PRESET_CENTER_TOP)
	_overlay.offset_top = 18
	_overlay.offset_left = -534
	_overlay.offset_right = 534
	_overlay.grow_vertical = GROW_DIRECTION_END
	add_child(_overlay)
	var row := UI.hbox(18)
	_overlay.add_child(row)
	var v := UI.vbox(4)
	v.size_flags_horizontal = SIZE_EXPAND_FILL
	_title = UI.heading(I18n.t("Benchmark"), 29)
	_stats = UI.label(I18n.t("Loading the arena…"), 21, UI.DIM)
	_bar = UI.bar(0.0, UI.ACCENT, 480, 7)
	_bar.size_flags_horizontal = SIZE_EXPAND_FILL
	v.add_child(_title)
	v.add_child(_stats)
	v.add_child(_bar)
	row.add_child(v)
	var stop := UI.button(I18n.t("Cancel"), close, false, 24)
	stop.custom_minimum_size = Vector2(168, 62)
	stop.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(stop)
	_next.call_deferred()


func _next() -> void:
	if _closed:
		return
	if results.size() == LEVELS.size() or _thermal >= 2:
		_restore()
		_summary()
		return
	var tier: String = LEVELS[results.size()]
	Quality.preview(tier)
	_title.text = "%s   ·   %s    \u2066%d / 3\u2069" % [I18n.t("Benchmark"), I18n.t(tier.capitalize()), results.size() + 1]
	_stats.text = I18n.t("Warming up")
	seed(52025)
	game = Match.new()
	game.hud = HUD.new()
	add_child(game.hud)
	add_child(game)
	game.set_process(false)
	game.preload_assets(["ghost"])
	game.start({"car": Data.car("ghost"), "map": Data.MAPS[3], "diff": Data.DIFFICULTY[1],
		"upgrades": {}, "mode": "deathmatch"})
	game.hud.set_process_input(false)
	game.hud.visible = false
	game.countdown = 0.001
	game.player.ai = {"target": null, "retarget": 0.0, "stuck": 0.0, "reverse_t": 0.0,
		"rocket_t": 2.0, "strafe": 1.0, "special_t": 3.0}
	_frames.clear()
	_total_step = 0
	_total_gpu = 0
	_render_cpu = 0
	_gpu_count = 0
	_burst = 0
	_measured = 0
	_sampling = false
	_next_sensor = 0.0
	_current_sum = 0
	_current_samples = 0
	_start = Time.get_ticks_usec()
	_last = _start
	set_process(true)


func _cpu_time() -> float:
	if _android_process:
		return float(_android_process.getElapsedCpuTime())
	return -1.0


func _process(_dt: float) -> void:
	var now := Time.get_ticks_usec()
	var dt := (now - _last) * 0.000001
	var elapsed := (now - _start) * 0.000001
	_last = now
	if elapsed >= WARMUP and not _sampling:
		_sampling = true
		_cpu_start = _cpu_time()
		return
	var sim_dt := minf(dt, 0.05)
	var tick := Time.get_ticks_usec()
	game._think(game.player, sim_dt)
	game._process(sim_dt)
	if elapsed >= 0.65 + _burst * 1.6:
		var p := game.player
		var blast := p.position + p.forward() * 12.0
		game.fx.explosion(blast, 1.3, "car")
		_burst += 1
	var step_ms := (Time.get_ticks_usec() - tick) / 1000.0
	_bar.value = (results.size() + elapsed / (WARMUP + SAMPLE)) / LEVELS.size()
	if elapsed < WARMUP or dt <= 0:
		return
	_measured += dt
	if _measured >= _next_sensor:
		_next_sensor += 0.8
		_read_sensors()
	_frames.append(dt * 1000.0)
	_total_step += step_ms
	var rid := get_viewport().get_viewport_rid()
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(rid)
	_render_cpu += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	if gpu > 0.0:
		_total_gpu += gpu
		_gpu_count += 1
	if _frames.size() % 8 == 1:
		_stats.text = "%.0f FPS    ·    %s    ·    %s" % [_frames.size() / _measured,
			_ms(_total_step / _frames.size()), I18n.t("Driving and explosions")]
	if _measured >= SAMPLE or _thermal >= 2:
		_record()


func _read_sensors() -> void:
	# Android's CURRENT_NOW is a signed, whole-device current in microamps.
	# Ignore charging, unsupported values and nonstandard positive readings.
	if _battery and not _battery.isCharging():
		var ua := int(_battery.getIntProperty(2))
		if ua < 0 and ua > -2147483648:
			_current_sum += -ua * 0.001
			_current_samples += 1
	if _power:
		_thermal = maxi(_thermal, int(_power.getCurrentThermalStatus()))


func _record() -> void:
	set_process(false)
	var cpu := -1.0
	if _cpu_start >= 0:
		cpu = clampf((_cpu_time() - _cpu_start) / (_measured * 10.0 * maxi(OS.get_processor_count(), 1)), 0.0, 100.0)
	var mem := float(_android_debug.getPss()) / 1024.0 if _android_debug else 0.0
	var vram := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0
	_frames.sort()
	var n := _frames.size()
	results.append({"id": LEVELS[results.size()], "fps": n / _measured, "p95": _frames[ceili(n * 0.95) - 1],
		"ma": _current_sum / maxi(1, _current_samples), "heat": _thermal,
		"gpu": _total_gpu / maxi(1, _gpu_count), "step": _total_step / n, "cpu": cpu, "mem": mem, "vram": vram, "render": _render_cpu / n})
	_release_game()
	_stats.text = I18n.t("Loading the arena…")
	await get_tree().process_frame
	_next.call_deferred()


## Choose the sharpest tier with spare time for bursts. A missing timer isn't a zero-cost GPU.
static func choose(rows: Array) -> Dictionary:
	if rows.any(func(r): return r.get("heat", -1) >= 2):
		return {"id": "low", "cap": 30, "met": false}
	for cap in [60, 30]:
		var budget := 1000.0 / float(cap)
		for i in range(rows.size() - 1, -1, -1):
			var r: Dictionary = rows[i]
			if r.fps < cap * 0.93 or r.p95 > budget * 1.28 or r.step > budget * 0.60:
				continue
			if r.gpu > budget * 0.72 or r.cpu > 75.0 or (r.id == "high" and (r.gpu <= 0 or r.get("heat", -1) > 0)):
				continue
			return {"id": r.id, "cap": cap, "met": true}
	return {"id": "low", "cap": 30, "met": false}


func _ms(value: float) -> String:
	return "%.1f ms" % value if value > 0 else "—"


func _row(parent: Control, values: Array, color: Color, header := false) -> void:
	var row := UI.hbox(6)
	for val in values:
		var label := UI.label(val, 21 if header else 25, color, UI.font_head if not header else null)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(label)
	parent.add_child(row)


func _summary() -> void:
	recommendation = choose(results)
	_overlay.queue_free()
	var bg := ColorRect.new()
	bg.color = Color("161515")
	add_child(UI.full(bg))
	var panel := UI.panel(0.86)
	panel.set_anchors_and_offsets_preset(PRESET_CENTER)
	panel.offset_left = -585
	panel.offset_right = 585
	panel.grow_vertical = GROW_DIRECTION_BOTH
	add_child(panel)
	var v := UI.vbox(11)
	panel.add_child(v)
	v.add_child(UI.heading(I18n.t("Benchmark results"), 39))
	var pick := "%s    ·    %s    ·    \u2066%d FPS\u2069" % [I18n.t("Recommended"), I18n.t(recommendation.id.capitalize()), recommendation.cap]
	v.add_child(UI.label(pick, 31, UI.ACCENT_2, UI.font_head))
	var android: bool = results[0].cpu >= 0
	var pss := results.all(func(r): return r.mem > 0)
	var titles := [I18n.t("Graphics"), "FPS", I18n.t("Frame P95"), I18n.t("Simulation"), "GPU",
		"CPU" if android else I18n.t("Draw time"), "RAM (PSS)" if pss else "VRAM"]
	if _battery:
		titles.append(I18n.t("Battery"))
	_row(v, titles, UI.DIM, true)
	for r in results:
		var mem: float = r.mem if pss else r.vram
		var values := [I18n.t(r.id.capitalize()), "%.1f" % r.fps, _ms(r.p95), _ms(r.step), _ms(r.gpu),
			"%.1f%%" % r.cpu if android else _ms(r.get("render", 0.0)),
			"%.0f MB" % mem if mem > 0 else "—"]
		if _battery:
			values.append("%.0f mA" % r.ma if r.ma > 0 else "—")
		_row(v, values, UI.GOOD if r.id == recommendation.id else UI.TEXT)
	var note := I18n.t("Lower frame times are better. P95 covers 95% of frames. A dash means unavailable.")
	if android:
		note += "  " + I18n.t("CPU is the game's share across cores. Memory is approximate.")
	if _battery:
		note += "  " + I18n.t("Battery is the whole device's average discharge while unplugged.")
	if _thermal >= 2:
		note += "  " + I18n.t("Android reported thermal throttling. Test stopped early.")
	elif not recommendation.met:
		note += "  " + I18n.t("Even Low struggled. Try 30 FPS.")
	var hint := UI.label(note, 20, UI.DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	var actions := UI.hbox(16)
	for b in [UI.button(I18n.t("Apply settings"), apply, true, 26), UI.button(I18n.t("Keep my settings"), close, false, 26)]:
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 70
		actions.add_child(b)
	v.add_child(actions)


func apply() -> void:
	if recommendation.is_empty() or _closed:
		return
	Save.state.graphics = recommendation.id
	Save.state.fps = recommendation.cap
	Save.write()
	close()


func _release_game() -> void:
	if game:
		game.quit()
		game.hud.queue_free()
		game.queue_free()
		game = null


func _restore() -> void:
	set_process(false)
	_release_game()
	Quality.match_end()
	Quality.apply_setting()
	randomize()


func close() -> void:
	if _closed:
		return
	_closed = true
	_restore()
	closed.emit()

extends Node
## Effects and vehicle audio (sources in assets/sfx/CREDITS.txt).
## Load the small sound bank once, before a match.
## World sounds play on a fixed pool of 3D voices placed where the sound happens: Godot pans and fades them
## against the camera. When the pool is busy the quietest, oldest voice is reused instead of piling up more.

const DIR := "res://assets/sfx/"
const BANKS := {
	"gun": ["gun_1", "gun_2", "gun_3", "gun_4"],
	"gun_heavy": ["gun_heavy_1", "gun_heavy_2", "gun_heavy_3"],
	"gun_light": ["gun_light_1", "gun_light_2", "gun_light_3"],
	"boom_small": ["boom_small"], "boom_rocket": ["boom_rocket"], "boom_big": ["boom_car"],
	"launch": ["launch"], "launch_heavy": ["launch_heavy"],
}
const ONESHOTS := ["click", "confirm", "denied", "purchase", "ready", "ability_end", "crunch", "hit", "hurt", "pickup",
	"powerup", "flame", "railgun", "alarm", "wind", "streak", "count", "count_go", "win", "lose", "incoming", "incoming_hit", "boom_nuke",
	"ab_smoke", "ab_dash", "ab_toxic", "ab_riptide", "ab_zap", "ab_charge", "ab_roar", "ab_cannon", "ab_shield"]
## The gearbox, exhaust balance and pitch are independent of the driving physics.
const ENGINE_CLASS := {"wraith": "sport", "toxic": "sport", "venom": "sport", "ghost": "street",
	"megalodon": "street", "siren": "muscle", "rex": "heavy", "titan": "heavy",
	"reaper": "tank", "colossus": "tank"}
const ENGINE_TUNE := {"wraith": 1.09, "toxic": 1.02, "venom": 1.16, "ghost": 1.0, "megalodon": 0.89,
	"siren": 0.96, "rex": 0.85, "titan": 0.76, "reaper": 1.0, "colossus": 0.9}
const DRIVES := {
	"sport": {"gears": [0.29, 0.55, 0.79, 1.0], "body": "motor_cruise", "exhaust": 0.74},
	"street": {"gears": [0.34, 0.62, 0.85, 1.0], "body": "motor_cruise", "exhaust": 0.58},
	"muscle": {"gears": [0.36, 0.67, 1.0], "body": "motor_coast", "exhaust": 0.82},
	"heavy": {"gears": [0.4, 0.71, 1.0], "body": "motor_coast", "exhaust": 0.46},
	"tank": {"gears": [0.3, 0.6, 0.82, 1.0], "body": "eng_tank_loop", "exhaust": 0.0},
}
const ENGINE_VOICES := 4
const WORLD_VOICES := 28
const UI_VOICES := 8
const GUN_VOICES := 10

var streams := {}
var _world: Array[AudioStreamPlayer3D] = []
var _world_t: Array[float] = []
var _ui: Array[AudioStreamPlayer] = []
var _ui_i := 0
var _engine_layers: Array[AudioStreamPlayer] = []
var _engine_class := "street"
var _drive: Dictionary = DRIVES.street
var _tune := 1.0
var _engine_on := false
var _gear := 1
var _rpm := 0.0
var _load_amt := 0.0
var _shift_t := 0.0
var _scrub: AudioStreamPlayer
var _gear_hit: AudioStreamPlayer
var _near: AudioStreamPlayer3D
var _near_car: Car
var _near_gain := 0.0
var _scrub_gain := 0.0
var _gear_hold := 0.0
var _shaft_speed := 0.0
var _release_t := 0.0
var _music: AudioStreamPlayer
var _music_id := ""
var _guns_playing := 0
var _now := 0.0
var _boom_times: Array[float] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	for list in BANKS.values():
		for n in list:
			_load(n)
	for n in ONESHOTS:
		_load(n)
	for name in ["eng_tank_loop", "motor_idle", "motor_coast", "motor_cruise", "motor_pull",
			"motor_roar", "motor_rumble", "motor_gravel"]:
		var loop := _load(name)
		if loop is AudioStreamOggVorbis:
			loop.loop = true
	for i in WORLD_VOICES:
		var p := AudioStreamPlayer3D.new()
		p.bus = "SFX"
		p.max_distance = 140.0
		p.unit_size = 18.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.panning_strength = 0.8
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p)
		_world.append(p)
		_world_t.append(-99.0)
	for i in UI_VOICES:
		var u := AudioStreamPlayer.new()
		u.bus = "SFX"
		add_child(u)
		_ui.append(u)
	for i in ENGINE_VOICES:
		var e := AudioStreamPlayer.new()
		e.bus = "SFX"
		add_child(e)
		_engine_layers.append(e)
	_scrub = AudioStreamPlayer.new()
	_gear_hit = AudioStreamPlayer.new()
	_near = AudioStreamPlayer3D.new()
	for e in [_scrub, _gear_hit, _near]:
		e.bus = "SFX"
		add_child(e)
	_scrub.stream = streams.motor_gravel
	_gear_hit.stream = _load("motor_shift")
	_near.max_distance = 50.0
	_near.unit_size = 12.0
	_near.panning_strength = 1.15
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	apply_settings()


func _process(dt: float) -> void:
	_now += dt


func _load(n: String) -> AudioStream:
	if streams.has(n):
		return streams[n]
	for ext in [".ogg", ".mp3", ".wav"]:
		var path: String = DIR + n + ext
		if ResourceLoader.exists(path):
			var s: AudioStream = load(path)
			streams[n] = s
			return s
	push_warning("missing sound " + n)
	return null


func _setup_buses() -> void:
	if AudioServer.get_bus_index("SFX") == -1:
		for name in ["SFX", "Music"]:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, name)
			AudioServer.set_bus_send(i, "Master")
	# a soft compressor and a hard limiter on the master keep stacked explosions loud but never clipping
	var comp := AudioEffectCompressor.new()
	comp.threshold = -10.0
	comp.ratio = 4.0
	comp.attack_us = 3000.0
	comp.release_ms = 180.0
	AudioServer.add_bus_effect(0, comp)
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -0.5
	AudioServer.add_bus_effect(0, lim)


func apply_settings() -> void:
	var st: Dictionary = Save.state
	var v: Dictionary = st.volume
	AudioServer.set_bus_volume_db(0, linear_to_db(max(0.001, v.master)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(max(0.001, v.sfx)))
	AudioServer.set_bus_mute(AudioServer.get_bus_index("SFX"), not st.sound)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(max(0.001, v.music * 0.8)))
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), not st.music)


# ---------- playback ----------

## Non-positional sound (UI, the player's own feedback).
func play(n: String, vol := 1.0, pitch := 1.0) -> void:
	var s: AudioStream = streams.get(n)
	if s == null:
		return
	var p := _ui[_ui_i]
	_ui_i = (_ui_i + 1) % _ui.size()
	p.stream = s
	p.volume_db = linear_to_db(max(0.001, vol))
	p.pitch_scale = pitch
	p.play()


## A sound in the world. Returns the voice used (or null when skipped).
func play_at(n: String, pos: Vector3, vol := 1.0, pitch := 1.0, offset := 0.0) -> AudioStreamPlayer3D:
	var s: AudioStream = streams.get(n)
	if s == null:
		return null
	var best := -1
	var best_t := INF
	for i in _world.size():
		if not _world[i].playing:
			best = i
			break
		if _world_t[i] < best_t:
			best_t = _world_t[i]
			best = i
	var p := _world[best]
	p.stream = s
	p.global_position = pos
	p.volume_db = linear_to_db(max(0.001, vol))
	p.pitch_scale = pitch
	_world_t[best] = _now
	p.play(max(0.0, offset))
	return p


func bank_at(bank: String, pos: Vector3, vol := 1.0, pitch := 1.0) -> AudioStreamPlayer3D:
	var list: Array = BANKS[bank]
	return play_at(list[randi() % list.size()], pos, vol, pitch * randf_range(0.95, 1.05))


## Machine gun: the calibre picks the recording; the number of guns heard at once is capped.
func gun(pos: Vector3, calibre: float, vol := 1.0) -> void:
	if _guns_playing >= GUN_VOICES:
		return
	var bank := "gun_heavy" if calibre < 0.88 else ("gun_light" if calibre > 1.1 else "gun")
	var p := bank_at(bank, pos, vol * 0.9, calibre if bank == "gun" else 1.0)
	if p:
		_guns_playing += 1
		get_tree().create_timer(0.2, true, false, true).timeout.connect(func(): _guns_playing -= 1)


## Explosion sized like the blast; at most three start within a third of a second.
func explosion(pos: Vector3, size := 1.0) -> void:
	_boom_times = _boom_times.filter(func(t): return _now - t < 0.35)
	if _boom_times.size() >= 3:
		return
	_boom_times.append(_now)
	var bank := "boom_small" if size < 0.65 else ("boom_rocket" if size < 1.3 else "boom_big")
	bank_at(bank, pos, 1.1, randf_range(0.92, 1.04))


func rocket(pos: Vector3, heavy := false, vol := 1.0) -> void:
	bank_at("launch_heavy" if heavy else "launch", pos, vol)


## Red-zone shell: the falling whistle, started so it ends on impact `secs` from now.
func incoming(secs: float, pos: Vector3, vol := 1.0) -> void:
	var s: AudioStream = streams.get("incoming")
	if s == null:
		return
	var len := s.get_length()
	play_at("incoming", pos, vol, 1.0, len - min(len, secs))


## The big blast of a red-zone shell or a mini nuke.
func nuke_blast(pos: Vector3, vol := 1.2) -> void:
	_boom_times.append(_now)
	play_at("boom_nuke", pos, vol)


## An enemy rocket about to hit the player: whoosh and blast in one recording, its blast 0.34 s in.
const INCOMING_HIT_AT := 0.34


func incoming_hit(pos: Vector3, vol := 1.0) -> void:
	_boom_times.append(_now)
	play_at("incoming_hit", pos, vol)


# ---------- engine ----------

func engine_start(car_id: String) -> void:
	engine_stop()
	_engine_class = ENGINE_CLASS.get(car_id, "street")
	_drive = DRIVES[_engine_class]
	_tune = ENGINE_TUNE.get(car_id, 1.0)
	_gear = 1
	_rpm = 0.0
	_load_amt = 0.0
	_shift_t = 0.0
	_gear_hold = 0.0
	_shaft_speed = 0.0
	_release_t = 0.0
	_scrub_gain = 0.0
	_engine_on = true
	# Keep the tracked vehicles' original recording. Start muted and fade in on the first update.
	var layers := [_drive.body] if _engine_class == "tank" else ["motor_idle", _drive.body, "motor_pull", "motor_roar"]
	for i in layers.size():
		var p := _engine_layers[i]
		p.stream = streams[layers[i]]
		p.volume_db = -80.0
		p.play()
		p.stream_paused = true


## throttle -1..1 and speed as a fraction of top speed (negative when reversing).
func engine_set(throttle: float, speed_frac: float, dt: float, slip := 0.0, airborne := false, boost := false) -> void:
	if not _engine_on or dt <= 0.0:
		return
	var sp := minf(absf(speed_frac), 1.15)
	var braking := sp > 0.05 and speed_frac * throttle < 0.0
	var th := 0.0 if braking else minf(absf(throttle), 1.0)
	_update_rev(sp, th, speed_frac < -0.02, airborne, boost, dt)
	_update_tyres(sp, absf(slip), braking, airborne, dt)
	if _engine_class == "tank":
		_voice(0, 0.31 + 0.19 * _load_amt + 0.12 * _rpm, lerpf(0.82, 1.45, _rpm))
		return
	# At light load, the lower engine tone carries through. Pressing the pedal opens
	# the exhaust. The body and both overtones rise together through each gear.
	var running := smoothstep(0.06, 0.50, _rpm)
	var pull := smoothstep(0.24, 0.78, _rpm)
	var top := smoothstep(0.54, 0.99, _rpm)
	var load_gain := 0.18 + 0.82 * _load_amt
	var exhaust: float = _drive.exhaust * top * load_gain
	var body := 0.42 + _load_amt * 0.20 - pull * _load_amt * 0.26
	var note := 0.59 + 0.95 * _rpm
	_voice(0, 0.40 * sqrt(1.0 - running), 0.96 + _rpm * 0.95)
	_voice(1, body * sqrt(running), note)
	_voice(2, pull * load_gain * (0.68 - 0.38 * exhaust), 0.79 * note)
	_voice(3, exhaust, 0.67 * note)


func _update_rev(sp: float, th: float, reversing: bool, airborne: bool, boost: bool, dt: float) -> void:
	# Smooth the road-speed jumps caused by a boost or impact before selecting a gear.
	var gears: Array = _drive.gears
	_shaft_speed = move_toward(_shaft_speed, sp, dt * (0.43 if sp > _shaft_speed else 1.9))
	_gear_hold = maxf(0.0, _gear_hold - dt)
	_shift_t = maxf(0.0, _shift_t - dt)
	_release_t = maxf(0.0, _release_t - dt)
	var before := _gear
	if reversing or sp < 0.04:
		_gear = 1
	elif not airborne:
		while _gear > 1 and sp < float(gears[_gear - 2]) * 0.68:
			_gear -= 1
		if _gear_hold <= 0.0 and _gear < gears.size() and minf(sp, _shaft_speed) > gears[_gear - 1]:
			_gear += 1
			_shift_t = 0.09 if boost else 0.13
			_gear_hold = 0.4
	if _gear < before:
		_shift_t = 0.0
		_gear_hold = 0.19
	# One short exhaust release when the engine unloads. Ignore pedal chatter.
	var upshift := _gear > before
	var unloading := _load_amt > 0.6 and _rpm > 0.54 and (upshift or th < 0.16)
	if _engine_class != "tank" and _release_t <= 0.0 and unloading:
		_release_t = 0.46
		_gear_hit.pitch_scale = _tune * (0.84 + 0.32 * _rpm)
		_gear_hit.volume_db = -11.0 if upshift else -8.0
		_gear_hit.play()
	var ratio := _shaft_speed / (0.56 if reversing else float(gears[_gear - 1]))
	var target := clampf(0.87 * ratio + th * 0.12, 0.0, 1.0)
	target = maxf(target, th * (0.94 if airborne else 0.23))
	if boost:
		target = maxf(target, 0.84)
	if _shift_t > 0.0:
		th *= 0.22
		target *= 0.89
	var response := 16.0 if _shift_t > 0.0 else (7.5 if target > _rpm else 5.0)
	_rpm = lerpf(_rpm, target, 1.0 - exp(-dt * response))
	_load_amt = lerpf(_load_amt, th, 1.0 - exp(-dt * 12.0))


func _update_tyres(sp: float, slip: float, braking: bool, airborne: bool, dt: float) -> void:
	var rub := maxf(smoothstep(0.10, 0.64, slip), 0.65 if braking else 0.0)
	var road := 0.0 if airborne else smoothstep(0.04, 0.57, sp) * (0.04 + 0.26 * rub)
	_scrub_gain = lerpf(_scrub_gain, road, 1.0 - exp(-dt * 12.0))
	if _scrub_gain > 0.005:
		_scrub.volume_db = linear_to_db(_scrub_gain)
		_scrub.pitch_scale = 0.67 + 0.31 * sp + 0.09 * rub
		if not _scrub.playing:
			_scrub.play()
	elif _scrub.playing:
		_scrub.stop()


func _voice(index: int, gain: float, pitch: float) -> void:
	var p := _engine_layers[index]
	if gain < 0.004:
		if not p.stream_paused:
			p.volume_db = -80.0
			p.stream_paused = true
		return
	p.pitch_scale = pitch * _tune
	p.volume_db = linear_to_db(gain)
	if p.stream_paused:
		p.stream_paused = false


## One spatial engine for close passes. Hysteresis and a short fade protect the
## listener from rapid source switching when several opponents cross paths.
func traffic(driver: Car, cars: Array[Car], dt: float) -> void:
	if not _engine_on:
		return
	var next: Car
	var best := 28.0 * 28.0
	for c in cars:
		if c == driver or not c.alive or c.hide_t > 0.0:
			continue
		var d := c.position.distance_squared_to(driver.position)
		if c == _near_car:
			d *= 0.76
		if d < best:
			next = c
			best = d
	if next != _near_car:
		_near_gain = move_toward(_near_gain, 0.0, dt * 4.0)
		_near.volume_db = linear_to_db(maxf(0.0001, _near_gain))
		if _near_gain > 0:
			return
		_near.stop()
		_near_car = next
		if next:
			var kind: String = ENGINE_CLASS.get(next.data.id, "street")
			_near.stream = streams.motor_rumble if kind in ["street", "muscle"] else streams[DRIVES[kind].body]
			_near.global_position = next.position
			_near.play()
	if next:
		var k := clampf(absf(next.speed) / next.stats.max_speed, 0.0, 1.15)
		_near.global_position = next.position
		_near.pitch_scale = (0.74 + k * 0.51) * float(ENGINE_TUNE.get(next.data.id, 1.0))
		_near_gain = move_toward(_near_gain, (0.11 + k * 0.23) * (1.0 - best / 784.0), dt * 2.5)
		_near.volume_db = linear_to_db(maxf(0.0001, _near_gain))


func engine_stop() -> void:
	_engine_on = false
	_near_car = null
	_near_gain = 0.0
	_near.stop()
	_gear_hit.stop()
	_scrub.stop()
	for p in _engine_layers:
		p.stop()


# ---------- music ----------

const MUSIC := {"lobby": "res://assets/music/lobby.mp3", "match": "res://assets/sfx/music_match.ogg"}


func has_music() -> bool:
	return ResourceLoader.exists(MUSIC.lobby) or ResourceLoader.exists(MUSIC.match)


func music(id: String) -> void:
	if id == _music_id and _music.playing:
		return
	_music_id = id
	var path: String = MUSIC[id]
	if not ResourceLoader.exists(path):
		music_stop()
		return
	var s = load(path)
	if s is AudioStreamMP3 or s is AudioStreamOggVorbis:
		s.loop = true
	_music.stream = s
	_music.volume_db = 0.0 if id == "lobby" else -6.0
	_music.play()


func music_stop() -> void:
	_music_id = ""
	_music.stop()

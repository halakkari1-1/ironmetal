extends RefCounted
## A bounded displacement field shared by the tyres, explosions and the ground shader.
## 32 is untouched soil. A larger value is deeper, a smaller value is a raised lip.
const N := 512
const ZERO := 32
const UNITS := 200.0
var samples := PackedByteArray()
var surface: Image
var texture: ImageTexture
var scale: float
var concrete: float
var ramps: Array
var soft: float
var dirty := false
var changed := false
var _time := 0.0
var _wheels := {}
var _upload := 0.0
var _physical: bool


func _init(map: Dictionary, jumps: Array, mat: ShaderMaterial, physical: bool) -> void:
	_physical = physical
	scale = N / float(map.size)
	concrete = map.size * map.concrete * 0.5
	ramps = jumps
	soft = 1.0 if map.id == "dustbowl" else 0.52 + float(map.floor.get("mud", 0.0)) * 0.65
	samples.resize(N * N)
	samples.fill(ZERO)
	surface = Image.create_from_data(N, N, false, Image.FORMAT_R8, samples)
	texture = ImageTexture.create_from_image(surface)
	mat.set_shader_parameter("pressure", texture)
	mat.set_shader_parameter("depth_scale", 1.0 if physical else 0.0)


func height(x: float, z: float) -> float:
	if not changed:
		return 0.0
	var u := x * scale + (N - 1) * 0.5
	var v := z * scale + (N - 1) * 0.5
	if u < 0 or v < 0 or u >= N - 1 or v >= N - 1:
		return 0.0
	var a := int(v) * N + int(u)
	var sx := u - int(u)
	var top := lerpf(samples[a], samples[a + 1], sx)
	var bot := lerpf(samples[a + N], samples[a + N + 1], sx)
	return (ZERO - lerpf(top, bot, v - int(v))) / UNITS


func _on_ramp(p: Vector2) -> bool:
	for r in ramps:
		var dx: float = p.x - r.x
		var dz: float = p.y - r.z
		if absf(dx * r.fx + dz * r.fz) < r.L * 0.5 and absf(dz * r.fx - dx * r.fz) < r.W * 0.5:
			return true
	return false


func crater(pos: Vector2, power: float) -> void:
	if power < 0.55 or _on_ramp(pos):
		return
	var center := pos * scale + Vector2.ONE * ((N - 1) * 0.5)
	var radius := clampf(1.35 + power * 1.48, 1.9, 5.8) * scale
	var deep := minf(0.96, 0.16 + 0.32 * power) * UNITS
	if maxf(absf(pos.x), absf(pos.y)) < concrete:
		deep *= 0.54
	var reach := ceili(radius * 1.18)
	for y in range(maxi(0, int(center.y) - reach), mini(N, int(center.y) + reach + 1)):
		for x in range(maxi(0, int(center.x) - reach), mini(N, int(center.x) + reach + 1)):
			var r := Vector2(x, y).distance_to(center) / radius
			if r > 1.17:
				continue
			var i := y * N + x
			# Break the silhouette without consuming the match's random sequence.
			var noise := float(((x * 73856093) ^ (y * 19349663)) & 255) / 255.0
			r *= 0.95 + 0.10 * noise
			var bowl := 1.0 - smoothstep(0.08, 0.88, r)
			var rim := 1.0 - smoothstep(0.0, 0.22, absf(r - 0.92))
			var depth := roundi(deep * (bowl - rim * (0.10 + 0.07 * noise)))
			if depth > 0:
				samples[i] = maxi(samples[i], mini(230, ZERO + depth))
			elif samples[i] <= ZERO:
				samples[i] = mini(samples[i], maxi(0, ZERO + depth))
	dirty = true
	changed = true


func tick(cars: Array, player: Car, dt: float) -> void:
	_time += dt
	_upload += dt
	var low := Quality.tier_id == "low"
	var interval := 0.1 if low else 0.0667
	if _time >= interval:
		_time = fmod(_time, interval)
		for c: Car in cars:
			var pos := Vector2(c.x, c.z)
			if not c.alive or c.air or _on_ramp(pos) or (low and c != player):
				c.rut_depth = 0.0
				_wheels.erase(c.nid)
				continue
			if absf(c.speed) < 1.0:
				_wheels.erase(c.nid)
				continue
			var f := Vector2(sin(c.heading), cos(c.heading))
			var axle := pos - f * c.dims.z * 0.32
			var span := Vector2(f.y, -f.x) * c.dims.x * 0.36
			var previous: Vector4 = _wheels.get(c.nid, Vector4(axle.x, axle.y, span.x, span.y))
			var start := Vector2(previous.x, previous.y)
			var wide := Vector2(previous.z, previous.w)
			var slipping := absf(c.slip) > 0.18 or c.skid_t > 0 or c.throttle * c.speed < -3.0
			var depth := roundi(soft * (22.0 if slipping else 12.0))
			if maxf(absf(pos.x), absf(pos.y)) < concrete:
				depth = 5 if slipping else 0
			if depth > 0 and start.distance_squared_to(axle) < 49.0:
				_track(start - wide, axle - span, depth)
				_track(start + wide, axle + span, depth)
			if _physical:
				var left := height(axle.x - span.x, axle.y - span.y)
				var right := height(axle.x + span.x, axle.y + span.y)
				var center := height(pos.x, pos.y)
				# The centre follows crater depth already. Compress only the ruts
				# that are deeper than the centre, with limited suspension travel.
				c.rut_depth = clampf(center - (left + right) * 0.5, 0.0, 0.085)
			_wheels[c.nid] = Vector4(axle.x, axle.y, span.x, span.y)
	if dirty and _upload >= interval:
		surface.set_data(N, N, false, Image.FORMAT_R8, samples)
		texture.update(surface)
		dirty = false
		_upload = 0.0


func _track(a: Vector2, b: Vector2, depth: int) -> void:
	var delta := (b - a) * scale
	var steps := maxi(1, ceili(delta.length()))
	var p := a * scale + Vector2.ONE * ((N - 1) * 0.5)
	for j in steps:
		p += delta / steps
		var x := roundi(p.x)
		var y := roundi(p.y)
		if x <= 0 or y <= 0 or x >= N - 1 or y >= N - 1:
			continue
		var i := y * N + x
		samples[i] = maxi(samples[i], ZERO + depth)
		var edge := ZERO + (depth >> 2)
		samples[i - 1] = maxi(samples[i - 1], edge)
		samples[i + 1] = maxi(samples[i + 1], edge)
		samples[i - N] = maxi(samples[i - N], edge)
		samples[i + N] = maxi(samples[i + N], edge)
	dirty = true
	changed = true

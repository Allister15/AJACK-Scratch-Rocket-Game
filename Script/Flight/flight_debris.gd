class_name FlightDebris
extends RefCounted
## A jettisoned stage: ballistic body (gravity + drag) inside the active SOI.

var x: float = 0.0
var y: float = 0.0
var vx: float = 0.0
var vy: float = 0.0
var angle: float = 0.0
var spin: float = 0.0
var age: float = 0.0
var alive: bool = true
var impact_body: StringName = &""
var node: Node2D = null


func step(world: FlightWorld, soi_id: StringName, t: float, h: float) -> void:
	if not alive:
		return
	world.compute_gravity_in_soi(soi_id, x, y)
	var ax: float = world.gx
	var ay: float = world.gy
	world.compute_drag_in_soi(soi_id, x, y, vx, vy, FlightSim.DRAG_K * 2.2, t)
	ax += world.drag_x
	ay += world.drag_y
	vx += ax * h
	vy += ay * h
	x += vx * h
	y += vy * h
	angle += spin * h
	age += h
	var d: float = sqrt(x * x + y * y)
	var rad: float = world.body_radius(soi_id)
	if d < rad + 400.0:
		var surf: float = world.surface_radius(soi_id, atan2(y, x)) if world.body_has_surface(soi_id) else rad
		if d <= surf + 0.5:
			alive = false
			impact_body = soi_id

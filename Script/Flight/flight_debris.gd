class_name FlightDebris
extends RefCounted
## A jettisoned stage: simple ballistic body (gravity + drag) in the same world as the rocket.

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


func step(world: FlightWorld, t: float, h: float) -> void:
	if not alive:
		return
	world.compute_gravity(x, y)
	var ax: float = world.gx
	var ay: float = world.gy
	var alt_e: float = sqrt(x * x + y * y) - world.earth_radius
	var rho: float = world.air_density(alt_e)
	if rho > 0.0:
		var k: float = FlightSim.DRAG_K * 2.2 * rho / world.earth_rho0 * sqrt(vx * vx + vy * vy)
		ax -= k * vx
		ay -= k * vy
	vx += ax * h
	vy += ay * h
	x += vx * h
	y += vy * h
	angle += spin * h
	age += h
	# contact: Earth
	if alt_e <= 0.5:
		alive = false
		impact_body = &"earth"
		return
	# contact: Moon
	var dx: float = x - world.mx
	var dy: float = y - world.my
	var d: float = sqrt(dx * dx + dy * dy)
	if d < world.moon_radius + 400.0:
		if d <= world.moon_surface_radius(atan2(dy, dx), t):
			alive = false
			impact_body = &"moon"

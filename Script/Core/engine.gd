class_name RocketEngine
extends RefCounted

## MAIN ENGINE (DO NOT TOUCH)
## gravity, throttle on/off thrust acceleration, steering, and ground collision.

## DO NOT CHANGE MF
## everything is ms/^2
const GRAVITY: float = 9.8           ## earth's Gravity 
const MAX_THRUST_ACCEL: float = 24.0 ## maximum rocket acceleration
const TURN_SPEED: float = 2.4        ## steering speed (rad)
const BODY_HALF_HEIGHT: float = 2.5  ## rocket's distance to its bottom (m)

## 2D POSITION AND VELOCITY
var x: float = 0.0  ## x and y are rocket position
var y: float = BODY_HALF_HEIGHT
var vx: float = 0.0    ## horizontal velocity
var vy: float = 0.0    ## vertical velocity
var angle: float = PI * 0.5 # PI/2 = pointing straight UP

## CONTROLS
var throttle: float = 1.0   ## 0.0 - 1.0 (%)
var throttle_on: bool = false ## throttle on/off
var turn_input: float = 0.0 ## -1 left, +1 right

## PHYSICS UPDATE
func step(dt: float) -> void:
	## rotate left/right
	angle = wrapf(angle - turn_input * TURN_SPEED * dt, -PI, PI)
	
	## gravity + thrust acceleration
	var ax: float = 0.0
	var ay: float = -GRAVITY
	if throttle_on and throttle > 0.001:
		var a_thrust: float = MAX_THRUST_ACCEL * throttle
		ax += cos(angle) * a_thrust
		ay += sin(angle) * a_thrust
	
	## motion integ (uses euler)
	vx += ax * dt
	vy += ay * dt
	x += vx * dt
	y += vy * dt
	
	## ground collision
	if y <= BODY_HALF_HEIGHT:
		y = BODY_HALF_HEIGHT
		if vy < 0.0:
			vy = 0.0
		vx *= maxf(0.0, 1.0 - 8.0 * dt)

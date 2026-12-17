class_name FlightFormat
extends RefCounted
## Number / text formatting shared by the HUD and the map.


static func dist(m: float) -> String:
	var a: float = absf(m)
	if a < 100.0:
		return "%.1f m" % m
	if a < 10000.0:
		return "%.0f m" % m
	if a < 1000000.0:
		return "%.2f km" % (m / 1000.0)
	if a < 1.0e9:
		return "%s km" % group(int(roundf(m / 1000.0)))
	return "%.2fM km" % (m / 1.0e9)


static func speed(mps: float) -> String:
	var a: float = absf(mps)
	if a < 1000.0:
		return "%.1f m/s" % mps
	return "%.2f km/s" % (mps / 1000.0)


static func accel(mps2: float) -> String:
	return "%.1f m/s²  (%.2f g)" % [mps2, mps2 / 9.8]


static func percent(v: float) -> String:
	return "%d%%" % int(roundf(v * 100.0))


static func group(n: int) -> String:
	var s: String = str(absi(n))
	var out: String = ""
	var count: int = 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("-" + out) if n < 0 else out


## Mission elapsed time. Negative / unset -> pre-launch.
static func met(seconds: float, launched: bool) -> String:
	if not launched:
		return "T-00:00:00"
	var s: int = int(floorf(seconds))
	var d: int = s / 86400
	var h: int = (s % 86400) / 3600
	var m: int = (s % 3600) / 60
	var sec: int = s % 60
	if d > 0:
		return "T+%dd %02d:%02d:%02d" % [d, h, m, sec]
	return "T+%02d:%02d:%02d" % [h, m, sec]


static func clock(seconds: float) -> String:
	var s: int = int(floorf(maxf(seconds, 0.0)))
	var d: int = s / 86400
	var h: int = (s % 86400) / 3600
	var m: int = (s % 3600) / 60
	var sec: int = s % 60
	if d > 0:
		return "%dd %02dh %02dm" % [d, h, m]
	if h > 0:
		return "%dh %02dm %02ds" % [h, m, sec]
	return "%dm %02ds" % [m, sec]

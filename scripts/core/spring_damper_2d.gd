class_name SpringDamper2D
extends RefCounted

# Stable across the full inspector range (k <= 1200, c <= 100), including
# the low-power 8–30 FPS profiles. Bound catch-up after suspending a laptop.
const MAX_STEP_SEC := 1.0 / 120.0
const MAX_CATCH_UP_SEC := 0.20

var enabled := true
var stiffness := 220.0
var damping := 16.0
var drag_inertia := 0.25
var float_amp := 0.0
var float_freq := 0.6
var float_phase := 0.0
var kpm_float_speed_mul := 0.0

var pos_offset := Vector2.ZERO
var pos_vel := Vector2.ZERO

var scale_offset := Vector2.ZERO
var scale_vel := Vector2.ZERO

var rot_offset_deg := 0.0
var rot_vel_deg := 0.0

var _wave_time := 0.0
var _drag_target := Vector2.ZERO

func configure(cfg: Dictionary, kpm_cfg: Dictionary = {}) -> void:
	enabled = bool(cfg.get("enabled", true))
	stiffness = float(cfg.get("stiffness", 220.0))
	damping = float(cfg.get("damping", 16.0))
	drag_inertia = float(cfg.get("drag_inertia", 0.25))
	float_amp = float(cfg.get("float_amp", 0.0))
	float_freq = float(cfg.get("float_freq", 0.6))
	float_phase = float(cfg.get("float_phase", 0.0))
	kpm_float_speed_mul = float(kpm_cfg.get("float_speed_mul", 0.0))

func add_impulse(d_pos: Vector2, d_scale: Vector2, d_rot_deg: float) -> void:
	if not enabled:
		return
	pos_vel += d_pos * 18.0
	scale_vel += d_scale * 18.0
	rot_vel_deg += d_rot_deg * 18.0
	pos_offset = (pos_offset + d_pos * 0.35).limit_length(42.0)
	scale_offset = (scale_offset + d_scale * 0.35).clamp(Vector2(-0.45, -0.45), Vector2(0.55, 0.55))
	rot_offset_deg = clampf(rot_offset_deg + d_rot_deg * 0.35, -45.0, 45.0)

func apply_drag_velocity(window_vel: Vector2) -> void:
	if not enabled or drag_inertia <= 0.001:
		return
	# Window velocity is sampled every frame. Drive a bounded displacement
	# instead of accumulating an impulse for every sample. Child springs
	# (a lantern hanging from a branch) can otherwise leave the canvas.
	_drag_target = -window_vel.limit_length(840.0) * (0.021 * drag_inertia)

func step(delta: float, typing_intensity: float) -> Dictionary:
	if not enabled:
		return {
			"pos": Vector2.ZERO,
			"scale": Vector2.ONE,
			"rot_deg": 0.0
		}

	var elapsed := clampf(delta, 0.0, MAX_CATCH_UP_SEC)
	_wave_time += elapsed * (1.0 + typing_intensity * kpm_float_speed_mul)
	var steps := maxi(1, ceili(elapsed / MAX_STEP_SEC))
	var dt := elapsed / steps
	for i in steps:
		pos_vel -= (stiffness * (pos_offset - _drag_target) + damping * pos_vel) * dt
		pos_offset += pos_vel * dt
		scale_vel -= (stiffness * scale_offset + damping * scale_vel) * dt
		scale_offset += scale_vel * dt
		var sway := clampf(_drag_target.x * .65, -16.0, 16.0)
		rot_vel_deg -= (stiffness * (rot_offset_deg - sway) + damping * rot_vel_deg) * dt
		rot_offset_deg += rot_vel_deg * dt
	if not _drag_target.is_zero_approx():
		_drag_target *= exp(-24.0 * elapsed)

	var wave_y := 0.0
	if float_amp > 0.01:
		wave_y = sin((_wave_time * float_freq * TAU) + float_phase) * float_amp

	return {
		"pos": pos_offset + Vector2(0.0, wave_y),
		"scale": Vector2(1.0 + scale_offset.x, 1.0 + scale_offset.y).clamp(Vector2(0.35, 0.35), Vector2(2.0, 2.0)),
		"rot_deg": rot_offset_deg
	}

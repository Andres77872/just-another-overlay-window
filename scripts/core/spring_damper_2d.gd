class_name SpringDamper2D
extends RefCounted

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
	# Lag behind window drag motion and sway slightly
	pos_vel -= window_vel * drag_inertia * 0.45
	rot_vel_deg -= clampf(window_vel.x * drag_inertia * 0.14, -180.0, 180.0)

func step(delta: float, typing_intensity: float) -> Dictionary:
	if not enabled:
		return {
			"pos": Vector2.ZERO,
			"scale": Vector2.ONE,
			"rot_deg": 0.0
		}

	var dt := minf(delta, 0.05)
	var freq_scale := 1.0 + typing_intensity * kpm_float_speed_mul
	_wave_time += dt * freq_scale

	# Symplectic Euler integration for stable spring-damper response
	var pos_acc := -stiffness * pos_offset - damping * pos_vel
	pos_vel += pos_acc * dt
	pos_offset += pos_vel * dt

	var scale_acc := -stiffness * scale_offset - damping * scale_vel
	scale_vel += scale_acc * dt
	scale_offset += scale_vel * dt

	var rot_acc := -stiffness * rot_offset_deg - damping * rot_vel_deg
	rot_vel_deg += rot_acc * dt
	rot_offset_deg += rot_vel_deg * dt

	var wave_y := 0.0
	if float_amp > 0.01:
		wave_y = sin((_wave_time * float_freq * TAU) + float_phase) * float_amp

	return {
		"pos": pos_offset + Vector2(0.0, wave_y),
		"scale": Vector2(1.0 + scale_offset.x, 1.0 + scale_offset.y).clamp(Vector2(0.35, 0.35), Vector2(2.0, 2.0)),
		"rot_deg": rot_offset_deg
	}

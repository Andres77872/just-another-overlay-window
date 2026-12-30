extends RefCounted

## What the author reads for each stored value of a rule. The manifest, the MCP
## server and the documentation keep using the stored names.
const EVENTS := {
	"state_poll": "While the conditions are true",
	"global_key_press": "Key pressed, in any program",
	"global_key_release": "Key released, in any program",
	"global_mouse_click": "Mouse click, in any program",
	"global_scroll": "Mouse wheel, in any program",
	"pet_click": "Click on the pet",
	"hitbox_click": "Click on a zone",
	"hitbox_hover_enter": "Pointer enters a zone",
	"hitbox_hover_exit": "Pointer leaves a zone",
	"anim_finished": "An animation ends",
	"counter_every_n": "Every N keys, clicks or scrolls",
	"counter_reached": "A counter reaches a goal",
	"periodic_timer": "Timer",
	"typing_streak_ended": "Typing stops",
	"pet_drag_start": "The pet is picked up",
	"pet_drag_drop": "The pet is dropped",
}
const CONDITIONS := {
	"always": "Always",
	"idle_time": "Seconds without input",
	"kpm": "Keys per minute",
	"cpm": "Clicks per minute",
	"apm": "Keys + clicks per minute",
	"typing_combo": "Keys in a row",
	"keys_held": "Keys held down",
	"counter_value": "Counter",
	"active_clip": "Current pose",
	"active_clip_has_tag": "Tag of the current pose",
	"mouse_over_pet": "Pointer over the pet",
	"pointer_distance": "Pointer distance (px)",
	"drag_direction": "Drag: -1 left, 1 right",
	"drag_speed": "Drag speed (px/s)",
	"drag_vertical": "Drag: -1 up, 1 down",
	"mouse_in_hitbox": "Pointer in zone",
	"is_dragging": "Being dragged",
	"time_of_day_hour": "Hour of the day (0-23)",
	"session_uptime_min": "Minutes since start",
	"random_chance": "Random chance (0-1)",
}
const COMPARISONS := {">=": "≥", "<=": "≤", ">": ">", "<": "<", "==": "=", "!=": "≠", "mod_eq_zero": "multiple of"}
const EQUALITY := {"==": "is", "!=": "is not"}
const METRICS := {
	"keys_today": "Keys today",
	"clicks_today": "Clicks today",
	"clicks_left_today": "Left clicks today",
	"clicks_right_today": "Right clicks today",
	"scroll_today": "Scrolls today",
	"keys_session": "Keys this session",
	"clicks_session": "Clicks this session",
	"keys_lifetime": "Keys, all time",
	"clicks_lifetime": "Clicks, all time",
}
const CHANNELS := {
	"action_auto": "Action, on a free layer",
	"posture": "Pose",
	"action_a": "Action, layer A",
	"action_b": "Action, layer B",
}
const MODES := {"single": "The first one", "round_robin": "Take turns", "random": "At random"}
const BUTTONS := {"left": "Left", "middle": "Middle", "right": "Right", "extra": "Extra", "double_left": "Double left", "any": "Any"}

## Shows words and keeps the stored value as metadata. A value missing from the
## choices stays selected and marked, so opening a rule never changes it.
static func fill(picker: OptionButton, words: Dictionary, current: String) -> void:
	picker.clear()
	for value in words:
		picker.add_item(str(words[value]))
		picker.set_item_metadata(-1, value)
	var chosen := words.keys().find(current)
	if chosen < 0:
		picker.add_item("%s (missing)" % current if not current.is_empty() else "Choose…")
		picker.set_item_metadata(-1, current)
		chosen = picker.item_count - 1
	picker.select(chosen)

## Names of zones, clips or tags are shown as they are.
static func plain(values: Array) -> Dictionary:
	var words := {}
	for value in values:
		words[value] = value
	return words

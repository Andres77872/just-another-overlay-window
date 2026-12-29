extends RefCounted

## A text timing aid, not audio analysis. One impulse per written vowel.
## Leave time for consonants and pauses, crossfade adjacent vowels, and
## return exactly to neutral at the end so there's no residual mouth shape.
const VOWELS := {"a": "aa", "e": "ee", "i": "ih", "o": "oh", "u": "ou"}
const FOLDS := {"á":"a", "é":"e", "í":"i", "ó":"o", "ú":"u", "ü":"u"}
const Tracks := preload("res://scripts/core/vrm/motion_tracks_3d.gd")

static func build(text: String, syllables_per_second: float, strength: float, face: VRMExpressionController) -> Dictionary:
	var events := []
	var cursor := 0.0
	var gap := 0.0
	var beat := 1.0 / clampf(syllables_per_second, 1.0, 12.0)
	var skipped: Array[String] = []
	for letter in text.to_lower().left(256):
		var vowel: String = FOLDS.get(letter, letter)
		if not VOWELS.has(vowel):
			if vowel in ".,;:!?\n":
				gap += 1.5
			elif vowel in " -":
				gap += 0.42
			continue
		cursor += minf(gap, 4.0)
		gap = 0.0
		var id: String = VOWELS[vowel]
		if face.has_expression(id):
			events.append([id, cursor])
		elif not skipped.has(id):
			skipped.append(id)
		cursor += 1.0
	var duration := (cursor + 0.26) * beat
	if duration > 120.0:
		return {"ok": false, "error": "The sequence exceeds 120 s. Use less text or increase speed."}
	if events.is_empty():
		return {"ok": false, "error": "Type vowels the avatar can pronounce."}
	var curves := {}
	for event in events:
		var arr: Array = curves.get_or_add(event[0], [[0.0, 0.0]])
		var start := float(event[1]) * beat
		Tracks.upsert(arr, start, 0.0)
		Tracks.upsert(arr, start + beat * 0.42, clampf(strength, 0, 1))
		Tracks.upsert(arr, start + beat * 0.73, clampf(strength, 0, 1) * 0.81)
		Tracks.upsert(arr, start + beat * 1.22, 0.0)
	for arr in curves.values():
		Tracks.upsert(arr, duration, 0.0)
	return {"ok": true, "expressions": curves, "duration": duration, "count": events.size(), "missing": skipped}

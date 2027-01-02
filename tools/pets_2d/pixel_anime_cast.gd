extends "res://scripts/studio/sprite_companion.gd"

## Four detailed hi-bit pixel-art anime desktop companions built from Agent
## Sprite Forge v2 clip bundles. All stage accessories are authored on a crisp
## nearest-neighbor 2x pixel grid so every sparkle, token, meter, bubble, and
## steam curl matches the character's 128x128 hi-bit silhouette.

const CAST := {
	"hana": [
		11,
		"Hana · Matcha Shrine",
		"sip",
		"charm",
		48,
		"Type to whisk fresh matcha. Tap Hana for a cozy sip, tap the tray for a paper-charm blessing, flick the wheel for fluttering charms, or drag her on her tea tray.",
	],
	"kira": [
		12,
		"Kira · Neon Deck",
		"hack",
		"scan",
		42,
		"Type to code on the hovering cyberdeck. Tap the visor to pull it down and scan, tap Kira for a victory wink, or watch the pixel KPM meters climb as you type.",
	],
	"yuki": [
		13,
		"Yuki · Frost Blade",
		"slash",
		"salute",
		52,
		"Type for rapid frost-sword kata. Tap Yuki for an ice crescent slash, tap her tiara for a knight salute, flick the wheel to spin her ice shards, or drag her to glide.",
	],
	"lina": [
		14,
		"Lina · Ember Cauldron",
		"brew",
		"wink",
		46,
		"Type to stir the bubbling potion. Tap the cauldron for an emerald brew reveal, tap her witch hat for a playful wink, or lift her for a windy flight.",
	],
}

const CLEAR := "#ffffff00"
const LIT := "#ffffffff"

var _pal := {}

func build(who: String, root: String) -> void:
	var profile: Array = CAST[who]
	failure = prepare(root.path_join(who).path_join("forge/animation-clips.json"), profile[1], profile[0], who)
	if not failure.is_empty():
		return
	var sig1: String = profile[2]
	var sig2: String = profile[3]
	for key in ["idle", "typing_flow", sig1, sig2, "settle", "nap", "wake", "rush"]:
		if not manifest.clips.has(key):
			failure = "Missing %s in %s" % [key, who]
			return
	_init_palette(who)
	reactions("weightless" if who == "yuki" else "playful", profile[4])
	manifest.description = profile[5]

	# Point the generic pet_click fallback to the character's full-body sig1
	# animation instead of SpriteCompanion's synthetic fallback bounce.
	for tr in manifest.triggers:
		if tr.id == "greet":
			tr.play.clips = [sig1]
	manifest.clips.erase("hello")

	# Crisp pixel-art rendering at exact 2x integer scale (128x128 -> 256x256).
	actor.filter = "nearest"
	actor.scale = [2.0, 2.0]

	if not cues[sig1].has("spark") or not cues[sig2].has("spark") or not cues.typing_flow.has_all(["beat", "accent"]):
		failure = "Rebuild beat, accent and spark cues for " + who
		return

	match who:
		"hana": _shrine_stage()
		"kira": _cyber_stage()
		"yuki": _frost_stage()
		"lina": _cauldron_stage()

	for d: int in [-1, 1]:
		_side_token(who, d)
	_celebration_stars(who, sig1, sig2)

	# Two distinct interactive body zones -> two distinct full-body animations!
	match who:
		"hana":
			zone("charm_zone", [-56, 36, 112, 76], BODY, "Raise the paper charm")
			tap("charm_zone", "charm")
			zone("greeting", [0, -18, 66], BODY, "Take a sip of matcha")
			tap("greeting", "sip")
		"kira":
			zone("visor_zone", [-54, -108, 108, 56], BODY, "Lower the cyber visor")
			tap("visor_zone", "scan")
			zone("greeting", [0, 12, 74], BODY, "Execute hack & wink")
			tap("greeting", "hack")
		"yuki":
			zone("tiara_zone", [-48, -112, 96, 56], BODY, "Frost knight salute")
			tap("tiara_zone", "salute")
			zone("greeting", [0, 12, 74], BODY, "Ice crescent slash")
			tap("greeting", "slash")
		"lina":
			zone("hat_zone", [-62, -116, 124, 62], BODY, "Tip witch hat & wink")
			tap("hat_zone", "wink")
			zone("greeting", [0, 18, 74], BODY, "Reveal bubbling potion")
			tap("greeting", "brew")

	rule("wheel", "global_scroll", ["echo_left", "echo_right"], "action_auto", 25, {}, 0.22)
	rule("finish_phrase", {"type": "typing_streak_ended", "min_keys": 14}, sig1, "posture", 36,
		test("is_dragging", "==", false), 8.5)
	var shortcut := rule("shortcut", "global_key_press", "sparkle", "action_b", 65, test("keys_held", ">=", 3), 1.2)
	shortcut.name = "Three keys together"
	rule("milestone_50", {"type": "counter_every_n", "metric": "keys_session", "every_n": 50}, "sparkle", "action_a", 55, {}, 2.0)
	rule("click_accent_l", {"type": "global_mouse_click", "button": "left"}, "tap_left", "action_auto", 18, {}, 0.14)
	rule("click_accent_r", {"type": "global_mouse_click", "button": "right"}, "tap_right", "action_auto", 18, {}, 0.14)

	for tr in manifest.triggers:
		if tr.id == "sleep":
			tr.play.wake_match_sec = manifest.clips.wake.duration
		if tr.id == "write":
			tr.play.blend_sec = 0.08
		if tr.id == "carry":
			tr.play.blend_sec = 0.07

	# Mark all secondary pieces as accessories so Compact mode keeps the clean
	# 128x128 pixel-art character alone when requested.
	for node in manifest.nodes:
		if node.id != BODY:
			node.accessory = true

func _init_palette(who: String) -> void:
	match who:
		"hana":
			_pal = {"ink": Color("#390205"), "a": Color("#e03a3e"), "b": Color("#f5d76e"), "c": Color("#79b86c"), "hi": Color("#fff7e2")}
		"kira":
			_pal = {"ink": Color("#15192b"), "a": Color("#3df5ff"), "b": Color("#ff3ea5"), "c": Color("#ffd25a"), "hi": Color("#effbff")}
		"yuki":
			_pal = {"ink": Color("#0f1a2f"), "a": Color("#7ce8ff"), "b": Color("#3c78d8"), "c": Color("#dcecff"), "hi": Color("#ffffff")}
		"lina":
			_pal = {"ink": Color("#330c02"), "a": Color("#55e669"), "b": Color("#ff8a2b"), "c": Color("#ffd257"), "hi": Color("#fff8db")}

## Build a crisp pixel-art RGBA image from an ASCII art grid (each char -> Color).
func _px(rows: Array, cmap: Dictionary, scale_px := 2) -> Image:
	var h := rows.size()
	var w := String(rows[0]).length()
	var img := Image.create(w * scale_px, h * scale_px, false, Image.FORMAT_RGBA8)
	for y in h:
		var line := String(rows[y])
		for x in w:
			var ch := line.substr(x, 1)
			if cmap.has(ch):
				img.fill_rect(Rect2i(x * scale_px, y * scale_px, scale_px, scale_px), cmap[ch])
	return img

func _pixel_piece(id: String, pos: Array, z: int, img: Image, parent := "") -> Dictionary:
	var node := piece(id, pos, z, img, parent)
	node.filter = "nearest"
	return node

func _token_image(who: String, side: int) -> Image:
	var cm := {".": Color(0, 0, 0, 0), "k": _pal.ink, "a": _pal.a, "b": _pal.b, "c": _pal.c, "w": _pal.hi}
	match who:
		"hana":
			if side < 0:
				# Crisp pixel-art paper ofuda talisman
				return _px([
					"..kkkkkk..",
					".kwwwwwwk.",
					".kwakkaak.",
					".kwaaaawk.",
					".kwwaawwk.",
					".kwabbawk.",
					".kwwaawwk.",
					".kwakkaak.",
					".kwwwwwwk.",
					"..kkkkkk..",
				], cm, 2)
			# Crisp pixel-art camellia blossom
			return _px([
				"...kkkk...",
				"..kaaaak..",
				".kaawaaak.",
				"kaaabbbaak",
				"kaabwwbaak",
				"kaaabbbaak",
				".kaaaaaak.",
				"..kckkck..",
				"...kcck...",
				"....kk....",
			], cm, 2)
		"kira":
			if side < 0:
				# Crisp pixel-art glowing cyan holo-cube
				return _px([
					"...kkkk...",
					"..kaaaak..",
					".kawaaawk.",
					"kaaawwaaak",
					"kakkwwkkak",
					"kakawwakak",
					"kaaabbbaak",
					".kabbbbak.",
					"..kbbbbk..",
					"...kkkk...",
				], cm, 2)
			# Crisp pixel-art magenta/cyan energy diamond
			return _px([
				"....kk....",
				"...kbbk...",
				"..kbwwbk..",
				".kbwbbwbk.",
				"kbbwaawbbk",
				"kbbwaawbbk",
				".kbbabbbk.",
				"..kbbbbk..",
				"...kbbk...",
				"....kk....",
			], cm, 2)
		"yuki":
			if side < 0:
				# Crisp pixel-art ice crystal shard
				return _px([
					"....kk....",
					"...kwwk...",
					"..kwaawk..",
					".kwcaaawk.",
					".kcaaaabk.",
					".kcaabbbk.",
					"..kabbbk..",
					"...kbbk...",
					"....kk....",
				], cm, 2)
			# Crisp pixel-art snowflake star
			return _px([
				"....kk....",
				".k..kw..k.",
				"..k.ka.k..",
				"...kwwk...",
				"kkwawwawkk",
				"...kwwk...",
				"..k.ka.k..",
				".k..kw..k.",
				"....kk....",
			], cm, 2)
		_:
			if side < 0:
				# Crisp pixel-art emerald potion vial
				return _px([
					"...kkkk...",
					"...kcck...",
					"...kwwk...",
					"..kwwwwk..",
					".kwaaaawk.",
					".kaawaaak.",
					".kaaaaaak.",
					"..kaaaak..",
					"...kkkk...",
				], cm, 2)
			# Crisp pixel-art golden ember star
			return _px([
				"....kk....",
				"...kcck...",
				"..kcwwck..",
				"kkcwwwwckk",
				".kcbwwbck.",
				"..kbbbbk..",
				".kbbkkbbk.",
				".kk....kk.",
			], cm, 2)

func _side_token(who: String, d: int) -> void:
	var tag := "left" if d < 0 else "right"
	var id := "token_" + tag
	var x := d * 116
	var y: int = {"hana": -52, "kira": -64, "yuki": -62, "lina": -58}[who]
	var chip := _pixel_piece(id, [x, y], 6, _token_image(who, d))
	spring(chip, 240, 18, 0.08, 2.8, 0.56, d * 0.9)
	effects(chip, 0.22)
	zone(id, [0, 0, 18], id, "Play " + tag + " accent")

	var tap_name := "tap_" + tag
	var strike: Dictionary = manifest.clips[tap_name]
	strike.duration = 0.26
	strike.impulses.append(impulse(id, [d * 2.0, -9.0], [0.30, 0.30], d * 20.0))

	var echo := "echo_" + tag
	var trail := {}
	trail[id] = {
		"position": [[0, [x, y]], [0.24, [x - d * 18, y - 26]], [0.50, [x - d * 26, y + 6]], [0.76, [x, y]]],
		"rotation_deg": [[0, 0], [0.76, d * 360]],
	}
	clip(echo, 0.76, false, trail, ["accent"], [impulse(id, [0, -5], [0.24, 0.24], 0)], "linear")
	tap(id, echo, "action_a" if d < 0 else "action_b")
	rule("point_" + tag, {"type": "hitbox_hover_enter", "zone_id": id}, tap_name, "action_auto", 12,
		test("active_clip_has_tag", "==", "idle"), 1.2)
	manifest.clips.nap.tracks[id] = {"modulate": [[0, "#aaaaff55"]]}

func _celebration_stars(who: String, sig1: String, sig2: String) -> void:
	var at1: float = cues[sig1].spark
	var at2: float = cues[sig2].spark
	var palette_cols: Array = [_pal.hi, _pal.a, _pal.b, _pal.c]
	var origin: Vector2 = {
		"hana": Vector2(-56, -40),
		"kira": Vector2(54, -42),
		"yuki": Vector2(0, -82),
		"lina": Vector2(-54, -36),
	}[who]
	var quick := {}
	for i in 6:
		var id := "gleam_%d" % i
		var col: Color = palette_cols[i % palette_cols.size()]
		var star_img := _px([
			"..k..",
			".kck.",
			"kcwck",
			".kck.",
			"..k..",
		], {".": Color(0, 0, 0, 0), "k": _pal.ink, "c": col, "w": _pal.hi}, 2)
		var v := Vector2.UP.rotated(i * TAU / 6.0)
		var tip := origin + v * (48 + (i % 2) * 12)
		var node := _pixel_piece(id, [0, 0], 9, star_img)
		node.interactive = false
		node.modulate = CLEAR
		var glint := {
			"position": [[0, [origin.x, origin.y]], [0.48, [tip.x, tip.y]]],
			"rotation_deg": [[0, -25], [0.48, 65]],
			"modulate": [[0, CLEAR], [0.08, LIT], [0.30, LIT], [0.48, CLEAR]],
			"scale": [[0, [0.5, 0.5]], [0.18, [1.2, 1.2]], [0.48, [0.7, 0.7]]],
		}
		quick[id] = glint
		for pair in [[sig1, at1], [sig2, at2]]:
			var cname: String = pair[0]
			var cue_t: float = pair[1]
			var timed := glint.duplicate(true)
			for track in timed.values():
				for key in track:
					key[0] = maxf(0.0, float(key[0]) + cue_t - 0.12)
			manifest.clips[cname].tracks[id] = timed
	clip("sparkle", 0.50, false, quick, ["light"])

func _shrine_stage() -> void:
	# Rising crisp pixel steam wisps above Hana's jade matcha bowl
	var cm := {".": Color(0, 0, 0, 0), "w": Color("#fff8e8d8"), "s": Color("#e8f0d8a8")}
	var wisp := _px([
		"..sw..",
		".sw...",
		"..ws..",
		"...ws.",
		"..sw..",
		".sw...",
	], cm, 2)
	for i in 2:
		var id := "steam_%d" % i
		var puff := _pixel_piece(id, [22 + i * 12, 46], 5, wisp)
		puff.modulate = CLEAR
		puff.interactive = false
		for cname in ["idle", "typing_flow", "sip", "nap"]:
			var pose: Dictionary = manifest.clips[cname]
			pose.interpolation = "linear"
			var end_t: float = pose.duration
			var start_t := 0.05 if i == 0 else end_t * 0.34
			var bx := 18.0 + i * 16.0
			pose.tracks[id] = {
				"position": [[0, [bx, 56]], [start_t, [bx, 56]], [end_t * 0.65, [bx + 5, 28]], [end_t, [bx + 9, 4]]],
				"modulate": [[0, CLEAR], [start_t, CLEAR], [end_t * 0.45, "#fff7e2cc"], [end_t * 0.78, "#fff7e277"], [end_t, CLEAR]],
			}

func _cyber_stage() -> void:
	# Crisp pixel-art KPM equalizer bars driven in real time by typing intensity!
	var fw := 24
	var fh := 12
	var atlas := Image.create(fw * 9 * 2, fh * 2, false, Image.FORMAT_RGBA8)
	var bar_cols := [_pal.a, _pal.b, _pal.c]
	for f in 9:
		var cell := Image.create(fw * 2, fh * 2, false, Image.FORMAT_RGBA8)
		# Dark crisp housing
		cell.fill_rect(Rect2i(0, 0, fw * 2, fh * 2), _pal.ink)
		cell.fill_rect(Rect2i(2, 2, fw * 2 - 4, fh * 2 - 4), Color("#1e243e"))
		for b in 6:
			var lvl := clampi(1 + roundi(f * (0.9 + 0.25 * sin(b * 1.4))), 1, 9)
			var col: Color = bar_cols[b % 3]
			var bx := 4 + b * 7
			for row in lvl:
				var by := (fh * 2 - 4) - (row + 1) * 2
				if by >= 2:
					cell.fill_rect(Rect2i(bx, by, 5, 2), col)
		atlas.blit_rect(cell, Rect2i(0, 0, fw * 2, fh * 2), Vector2i(f * fw * 2, 0))
	var file := art("cyber_meter", atlas)
	for d: int in [-1, 1]:
		var meter := piece("meter_" + ("left" if d < 0 else "right"), [d * 98, 72], 6)
		meter.filter = "nearest"
		meter.default_variant = "level"
		meter.variants.level = {"file": file, "hframes": 9, "vframes": 1, "driver": "intensity"}
		meter.interactive = false
		manifest.clips.typing_flow.tracks[meter.id] = {
			"position": [
				[0, [d * 98, 72]],
				[cues.typing_flow.beat, [d * 98, 69]],
				[cues.typing_flow.accent, [d * 98, 75]],
				[manifest.clips.typing_flow.duration, [d * 98, 72]],
			]
		}

func _frost_stage() -> void:
	# Subtle drifting frost particles scaling smoothly with typing speed (KPM)
	particles("frost_motes", BODY, [0, -16], "#b8f4ff", 22, -2, 54, 0.95)
	var flake_img := _px([
		".w.",
		"waw",
		".w.",
	], {".": Color(0, 0, 0, 0), "w": _pal.hi, "a": _pal.a}, 2)
	for i in 3:
		var id := "flake_%d" % i
		var fl := _pixel_piece(id, [0, 0], 5, flake_img)
		fl.modulate = CLEAR
		fl.interactive = false
		for cname in ["idle", "typing_flow", "slash", "salute"]:
			var pose: Dictionary = manifest.clips[cname]
			pose.interpolation = "linear"
			var end_t: float = pose.duration
			var t0 := i * end_t * 0.22
			var t1 := minf(end_t, t0 + end_t * 0.65)
			var sx := -76.0 + i * 76.0
			pose.tracks[id] = {
				"position": [[t0, [sx, -82]], [t1, [sx + (14 if i % 2 == 0 else -14), 52]]],
				"modulate": [[0, CLEAR], [t0, CLEAR], [t0 + 0.14, LIT], [maxf(t0 + 0.16, t1 - 0.16), LIT], [t1, CLEAR]],
			}

func _cauldron_stage() -> void:
	# Crisp pixel-art emerald bubbles rising out of Lina's cauldron
	var cm := {".": Color(0, 0, 0, 0), "k": _pal.ink, "a": _pal.a, "w": _pal.hi}
	var bub_img := _px([
		".kkk.",
		"kwaak",
		"kaaaK".to_lower(),
		".kkk.",
	], cm, 2)
	for i in 4:
		var id := "bubble_%d" % i
		var b := _pixel_piece(id, [0, 0], 5, bub_img)
		b.modulate = CLEAR
		b.interactive = false
		for cname in ["idle", "typing_flow", "brew", "rush"]:
			var pose: Dictionary = manifest.clips[cname]
			pose.interpolation = "linear"
			var end_t: float = pose.duration
			var t0 := i * end_t * 0.18
			var t1 := minf(end_t, t0 + end_t * 0.56)
			var bx := -56.0 + (i % 3) * 14.0
			pose.tracks[id] = {
				"position": [[t0, [bx, 62]], [t1, [bx + (8 if i % 2 == 0 else -6), -18]]],
				"modulate": [[0, CLEAR], [t0, CLEAR], [t0 + 0.10, LIT], [maxf(t0 + 0.12, t1 - 0.14), LIT], [t1, CLEAR]],
			}

func write(folder: String) -> Error:
	var pack := assemble()
	if not pack.ok:
		push_error(pack.error)
		return ERR_INVALID_DATA
	var result := PetPackIO.write_pack(folder.path_join(file_name), pack.files)
	print("%s · %d pixel drawings, %d clips, %d rules · %s" % [file_name, frame_count, manifest.clips.size(), manifest.triggers.size(), error_string(result)])
	return result

class_name PetAudioEditor
extends RefCounted

## Offline PCM audio editing utilities for Pet Studio and MCP.
## All edits write to a new immutable versioned .wav file under audio/ via
## PetPackIO.store_audio_buffer() so Ctrl+Z Undo always restores the previous file.

const OPERATIONS: Array[String] = [
	"crop",
	"auto_trim",
	"normalize",
	"fade",
	"reverse",
	"gain",
	"optimize_mono_22k"
]

static func edit_asset(pet_id: String, source_stream: AudioStream, source_rel_path: String,
		op: String, params: Dictionary = {}) -> Dictionary:
	if PetPackIO.is_builtin_pet(pet_id):
		return {"ok": false, "error": PetPackIO.BUILTIN_READ_ONLY}
	if source_stream == null:
		return {"ok": false, "error": "No audio stream loaded to edit."}
	var clean_op: String = op.to_lower().strip_edges()
	if not (clean_op in OPERATIONS):
		return {"ok": false, "error": "Unknown audio edit operation: " + op}

	var wav: AudioStreamWAV = AudioSecurityValidator.decode_to_pcm16_wav(source_stream)
	if wav == null or wav.data.is_empty():
		return {"ok": false, "error": "Could not decode audio stream to 16-bit PCM."}

	var was_compressed: bool = not (source_stream is AudioStreamWAV)
	var rate: int = clampi(wav.mix_rate, AudioSecurityValidator.MIN_WAV_SAMPLE_RATE, AudioSecurityValidator.MAX_WAV_SAMPLE_RATE)
	var ch: int = 2 if wav.stereo else 1
	var frame_bytes: int = ch * 2
	var raw: PackedByteArray = wav.data
	var total_frames: int = raw.size() / maxi(1, frame_bytes)
	if total_frames < 2:
		return {"ok": false, "error": "Audio asset is too short to edit."}

	var out_wav := AudioStreamWAV.new()
	out_wav.format = AudioStreamWAV.FORMAT_16_BITS
	out_wav.mix_rate = rate
	out_wav.stereo = (ch == 2)

	match clean_op:
		"crop":
			var total_sec: float = float(total_frames) / float(rate)
			var t0: float = clampf(float(params.get("start_sec", 0.0)), 0.0, maxf(0.0, total_sec - 0.02))
			var raw_t1: float = float(params.get("end_sec", total_sec))
			var t1: float = total_sec if raw_t1 <= t0 + 0.01 else clampf(raw_t1, t0 + 0.015, total_sec)
			var f0: int = clampi(int(floor(t0 * float(rate))), 0, total_frames - 2)
			var f1: int = clampi(int(ceil(t1 * float(rate))), f0 + 1, total_frames)
			out_wav.data = raw.slice(f0 * frame_bytes, f1 * frame_bytes)

		"auto_trim":
			var thresh_db: float = clampf(float(params.get("threshold_db", -42.0)), -72.0, -6.0)
			var thresh_lin: int = maxi(1, int(round(db_to_linear(thresh_db) * 32767.0)))
			var first_f: int = 0
			while first_f < total_frames:
				if _frame_peak(raw, first_f, ch) >= thresh_lin:
					break
				first_f += 1
			var last_f: int = total_frames - 1
			while last_f > first_f:
				if _frame_peak(raw, last_f, ch) >= thresh_lin:
					break
				last_f -= 1
			if first_f >= last_f:
				return {"ok": false, "error": "Audio appears completely silent below %.0f dB." % thresh_db}
			var pad: int = int(0.005 * float(rate))
			first_f = maxi(0, first_f - pad)
			last_f = mini(total_frames - 1, last_f + pad)
			out_wav.data = raw.slice(first_f * frame_bytes, (last_f + 1) * frame_bytes)

		"normalize":
			var target_db: float = clampf(float(params.get("target_db", -1.0)), -24.0, 0.0)
			var target_peak: float = db_to_linear(target_db) * 32767.0
			var peak: int = 0
			var sample_count: int = raw.size() / 2
			for i in range(sample_count):
				var v: int = absi(raw.decode_s16(i * 2))
				if v > peak:
					peak = v
			if peak < 1:
				return {"ok": false, "error": "Audio is silent and cannot be normalized."}
			var gain: float = target_peak / float(peak)
			var edited := raw.duplicate()
			for i in range(sample_count):
				edited.encode_s16(i * 2, clampi(roundi(float(raw.decode_s16(i * 2)) * gain), -32768, 32767))
			out_wav.data = edited

		"gain":
			var gain_db: float = clampf(float(params.get("gain_db", 0.0)), -36.0, 24.0)
			var mul: float = db_to_linear(gain_db)
			var edited := raw.duplicate()
			var sample_count: int = raw.size() / 2
			for i in range(sample_count):
				edited.encode_s16(i * 2, clampi(roundi(float(raw.decode_s16(i * 2)) * mul), -32768, 32767))
			out_wav.data = edited

		"fade":
			var fi_sec: float = clampf(float(params.get("fade_in_sec", 0.02)), 0.0, 10.0)
			var fo_sec: float = clampf(float(params.get("fade_out_sec", 0.04)), 0.0, 10.0)
			var fi_frames: int = mini(total_frames / 2, int(round(fi_sec * float(rate))))
			var fo_frames: int = mini(total_frames / 2, int(round(fo_sec * float(rate))))
			var edited := raw.duplicate()
			for f in range(total_frames):
				var env: float = 1.0
				if fi_frames > 0 and f < fi_frames:
					env = minf(env, float(f) / float(fi_frames))
				if fo_frames > 0 and f >= total_frames - fo_frames:
					env = minf(env, float(total_frames - 1 - f) / float(fo_frames))
				if env < 0.9999:
					var base: int = f * frame_bytes
					for c in range(ch):
						var s: int = raw.decode_s16(base + c * 2)
						edited.encode_s16(base + c * 2, clampi(roundi(float(s) * env), -32768, 32767))
			out_wav.data = edited

		"reverse":
			var edited := PackedByteArray()
			edited.resize(total_frames * frame_bytes)
			for f in range(total_frames):
				var src_off: int = (total_frames - 1 - f) * frame_bytes
				var dst_off: int = f * frame_bytes
				for b in range(frame_bytes):
					edited[dst_off + b] = raw[src_off + b]
			out_wav.data = edited

		"optimize_mono_22k":
			var target_rate: int = clampi(int(params.get("max_rate_hz", 22050)), AudioSecurityValidator.MIN_WAV_SAMPLE_RATE, 48000)
			var wav_bytes: PackedByteArray = AudioSecurityValidator.encode_pcm16_wav_bytes(wav)
			var opt := AudioStreamWAV.load_from_buffer(wav_bytes, {
				"force/mono": true,
				"force/max_rate": true,
				"force/max_rate_hz": target_rate
			})
			if opt == null or opt.data.is_empty():
				return {"ok": false, "error": "Failed to optimize audio to mono %d Hz." % target_rate}
			out_wav = opt

	if out_wav.get_length() < AudioSecurityValidator.MIN_AUDIO_DURATION_SEC:
		return {"ok": false, "error": "Edited audio would be shorter than 10 ms."}

	var encoded: PackedByteArray = AudioSecurityValidator.encode_pcm16_wav_bytes(out_wav)
	var base_slug: String = PetSchema.sanitize_slug(source_rel_path.get_file().get_basename())
	var suffix_slug: String = base_slug.left(42) + "_" + clean_op
	var stored: Dictionary = PetPackIO.store_audio_buffer(pet_id, encoded, suffix_slug, "wav")
	if not bool(stored.get("ok", false)):
		return stored
	stored["converted_to_wav"] = was_compressed
	stored["operation"] = clean_op
	return stored

static func _frame_peak(raw: PackedByteArray, frame_idx: int, ch: int) -> int:
	var off: int = frame_idx * ch * 2
	var pk: int = absi(raw.decode_s16(off))
	if ch == 2:
		pk = maxi(pk, absi(raw.decode_s16(off + 2)))
	return pk

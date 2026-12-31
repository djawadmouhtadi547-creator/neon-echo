extends Node
# ----------------------------------------------------------------------------
# Snd — music crossfade + pooled sfx players. All sounds are generated WAVs.
# ----------------------------------------------------------------------------
const MUSIC_DIR := "res://audio/music/"
const SFX_DIR := "res://audio/sfx/"
const SFX_NAMES := ["jump", "double_jump", "wall_jump", "dash", "grapple", "land", "death", "retry",
	"gem", "checkpoint", "warning", "trap", "boss_hit", "boss_phase", "launch", "button",
	"portal", "echo_near", "win", "ui_move", "ui_select", "hurt", "break"]

var _music: AudioStreamPlayer
var _music_old: AudioStreamPlayer
var _cur_music := ""
var _pool: Array = []
var _pool_i := 0
var _streams := {}
var _music_cache := {}
var _tween = null

func _ready() -> void:
	pause_mode = Node.PAUSE_MODE_PROCESS
	_music = AudioStreamPlayer.new()
	_music.pause_mode = Node.PAUSE_MODE_PROCESS
	add_child(_music)
	_music_old = AudioStreamPlayer.new()
	_music_old.pause_mode = Node.PAUSE_MODE_PROCESS
	add_child(_music_old)
	for i in range(10):
		var p := AudioStreamPlayer.new()
		p.pause_mode = Node.PAUSE_MODE_PROCESS
		add_child(p)
		_pool.append(p)

func _music_db() -> float:
	return linear2db(max(0.0001, Game.music_vol)) - 6.0

func _sfx_db(extra: float = 0.0) -> float:
	return linear2db(max(0.0001, Game.sfx_vol)) + extra

func _load_stream(path: String) -> AudioStream:
	if _streams.has(path):
		return _streams[path]
	var s = load(path)
	_streams[path] = s
	return s

func play_music(name: String, fade: float = 0.5) -> void:
	if name == _cur_music:
		return
	_cur_music = name
	var path := MUSIC_DIR + name + ".wav"
	var st = _load_stream(path)
	# stop old
	if _music.playing:
		_music_old.stream = _music.stream
		_music_old.volume_db = _music.volume_db
		_music_old.play(_music.get_playback_position())
	_music.stop()
	if st == null:
		_music_old.stop()
		return
	if st is AudioStreamSample:
		st.loop_mode = AudioStreamSample.LOOP_FORWARD
		st.loop_begin = 0
		st.loop_end = int(st.get_length() * st.mix_rate)
	_music.stream = st
	_music.volume_db = -60.0
	_music.play()
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_music, "volume_db", _music_db(), fade)
	if _music_old.playing:
		_tween.tween_property(_music_old, "volume_db", -60.0, fade)
		_tween.chain().tween_callback(_music_old, "stop")

func stop_music(fade: float = 0.4) -> void:
	_cur_music = ""
	if _music.playing:
		_music_old.stream = _music.stream
		_music_old.volume_db = _music.volume_db
		_music_old.play(_music.get_playback_position())
		_music.stop()
		if _tween != null and _tween.is_valid():
			_tween.kill()
		_tween = create_tween()
		_tween.tween_property(_music_old, "volume_db", -60.0, fade)
		_tween.tween_callback(_music_old, "stop")

func refresh_volume() -> void:
	if _music.playing:
		_music.volume_db = _music_db()

func sfx(name: String, extra_db: float = 0.0, pitch: float = 1.0) -> void:
	var st = _load_stream(SFX_DIR + name + ".wav")
	if st == null:
		return
	var p: AudioStreamPlayer = _pool[_pool_i]
	_pool_i = (_pool_i + 1) % _pool.size()
	p.stream = st
	p.volume_db = _sfx_db(extra_db)
	p.pitch_scale = pitch
	p.play()

func sfx_at(name: String, pos: Vector2, camera_pos: Vector2, extra_db: float = 0.0) -> void:
	var d := pos.distance_to(camera_pos)
	if d > 260.0:
		return
	sfx(name, extra_db - d / 260.0 * 8.0)

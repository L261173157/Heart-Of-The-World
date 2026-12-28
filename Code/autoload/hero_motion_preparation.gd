## Process-lifetime, bounded preparation of one unclaimed hero motion instance.
## Workers never access nodes. Leaving gameplay does not join an active worker:
## the next hero may claim that same finished instance, once, on the main thread.
extends Node

const PREPARE := preload("res://scripts/main/hd2d/rig/hero_motion_prepare.gd")
var _thread: Thread
var _job: RefCounted
var _prepared: Dictionary = {}
var failed := false
var jobs_started := 0
var results_claimed := 0

func request() -> void:
	if failed or _thread != null or not _prepared.is_empty():
		return
	_job = PREPARE.new()
	_thread = Thread.new()
	if _thread.start(Callable(_job, "prepare"), Thread.PRIORITY_LOW) != OK:
		_thread = null
		_job = null
		failed = true
	else:
		jobs_started += 1

func _process(_delta: float) -> void:
	if _thread != null and not _thread.is_alive():
		_prepared = _thread.wait_to_finish()
		_thread = null
		_job = null
		failed = _prepared.is_empty()

func is_preparing() -> bool:
	return _thread != null

func take_ready() -> Dictionary:
	var result := _prepared
	if not result.is_empty():
		# Transfer exclusive ownership of mutable solver/forehand data.
		_prepared = {}
		results_claimed += 1
	return result

func _exit_tree() -> void:
	# Application shutdown only. Never destroy an active worker.
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
		_job = null

class_name ColdCacheBuild
extends RefCounted
## The loading step for a cold city cache (update-cache-build-loading): on the first launch after
## an update, tile every facade chunk missing from the cache on worker threads with the count on
## the loading screen. Nothing else tiles until it returns: the streamer isn't set up yet, and
## the prewarm waits for it. A warm cache skips the step and leaves the screen alone.

const END := 0.85  # the loading bar after a cold cache build, before the spawn ring
const TEXT := "Building the city cache (first launch after an update): %d / %d"


## The loading bar during a cold build: [fraction, text]. It runs from `start` to END as chunks
## finish and never goes back past `start`.
static func step(start: float, done: int, total: int) -> Array:
	var t := clampf(float(done) / maxi(total, 1), 0.0, 1.0)
	return [lerpf(start, maxf(start, END), t), TEXT % [done, total]]


## Builds `pack`'s cold chunks, showing progress on `loading` (may be null) once per frame of
## `tree`, and the finished count before it returns. Returns {"cold", "failed"}.
static func run(pack: MapPack, loading: LoadingScreen, tree: SceneTree) -> Dictionary:
	var cold := pack.cold_facade_chunks()
	if cold.is_empty():
		return {"cold": 0, "failed": 0}
	var started := Time.get_ticks_msec()
	var task := pack.start_cold_facade_build(cold)
	var start := loading.progress() if loading != null else 0.0
	while not WorkerThreadPool.is_group_task_completed(task):
		_show(loading, step(start, pack.cold_build_done(), cold.size()))
		await tree.process_frame
	WorkerThreadPool.wait_for_group_task_completion(task)
	# The last chunks can finish between polls: always show the finished count, and let it draw.
	_show(loading, step(start, cold.size(), cold.size()))
	await tree.process_frame
	var failed := pack.cold_build_failed()
	print("testbed: city cache built, %d chunks (%d failed) on %d threads in %d ms" % [
		cold.size(), failed, maxi(1, OS.get_processor_count() - 1), Time.get_ticks_msec() - started])
	return {"cold": cold.size(), "failed": failed}


static func _show(loading: LoadingScreen, at: Array) -> void:
	if loading != null:
		loading.set_progress(at[0], at[1])

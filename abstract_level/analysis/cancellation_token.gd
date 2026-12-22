extends RefCounted
class_name CancellationToken

## Thread-safe cooperative cancellation flag.
## The UI thread may request cancellation while a worker thread polls it.
var _mutex := Mutex.new()
var _cancelled := false

func request_cancel() -> void:
	_mutex.lock()
	_cancelled = true
	_mutex.unlock()

func is_cancelled() -> bool:
	_mutex.lock()
	var result := _cancelled
	_mutex.unlock()
	return result

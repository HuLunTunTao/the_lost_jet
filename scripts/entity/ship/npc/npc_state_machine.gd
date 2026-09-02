class_name NpcStateMachine
extends Node

## 方案 B：State 子节点脚本，由 NpcPilot 拥有。编辑器可见、可热插拔。

var current: NpcState
var previous_state_name: String = "Idle"
var _states: Dictionary = {}


func setup(initial_name: String) -> void:
	_states.clear()
	for child in get_children():
		if child is NpcState:
			_states[child.name] = child
	if _states.has(initial_name):
		current = _states[initial_name]
	elif not _states.is_empty():
		current = _states.values()[0]


func start(pilot, ship: Ship) -> void:
	if current:
		current.enter(pilot, ship)


func current_name() -> String:
	return current.name if current else "Idle"


func transition_to(state_name: String, pilot, ship: Ship) -> void:
	if not _states.has(state_name):
		return
	var next: NpcState = _states[state_name]
	if next == current:
		return
	if current:
		previous_state_name = current.name
		current.exit(pilot, ship)
	current = next
	current.enter(pilot, ship)


func tick(pilot, ship: Ship, delta: float) -> void:
	if current == null:
		return
	var next_name := current.tick(pilot, ship, delta)
	if next_name != "" and next_name != current.name:
		transition_to(next_name, pilot, ship)

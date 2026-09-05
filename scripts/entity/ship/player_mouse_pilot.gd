class_name PlayerMousePilot
extends Pilot

const SLOT_ACTIONS: PackedStringArray = [
	"fire_slot_0",
	"fire_slot_1",
	"fire_slot_2",
	"fire_slot_3",
]


func poll_command(ship: Node2D) -> ShipCommand:
	var facing := Vector2.RIGHT
	if ship.has_method("facing_direction"):
		facing = ship.facing_direction()
	command.aim_direction = facing
	command.thrusting = false
	for i in 4:
		command.fire_slots[i] = false
		command.fire_held[i] = false

	if ship.get_window().has_focus():
		var to_mouse := ship.get_global_mouse_position() - ship.global_position
		if to_mouse.length_squared() > 0.0001:
			command.aim_direction = to_mouse.normalized()
		command.thrusting = Input.is_action_pressed("move_forward")
		for i in 4:
			command.fire_slots[i] = Input.is_action_just_pressed(SLOT_ACTIONS[i])
			command.fire_held[i] = Input.is_action_pressed(SLOT_ACTIONS[i])
	return command

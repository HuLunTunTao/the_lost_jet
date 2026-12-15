class_name ConvoyPilot
extends Pilot

var waypoint: Vector2

func poll_command(node: Node2D) -> ShipCommand:
	var ship := node as Ship
	var direction := (waypoint - ship.global_position).normalized()
	var correction := direction * 150.0 - ship.velocity
	command.aim_direction = correction.normalized() if correction.length() > 4.0 else direction
	command.thrusting = correction.length() > 4.0
	return command

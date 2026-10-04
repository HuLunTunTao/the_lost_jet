class_name PlayerMousePilot
extends Pilot

func poll_command(ship: Node2D) -> ShipCommand:
	return PlayerInputService.write_command(ship, command)

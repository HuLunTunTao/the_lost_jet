class_name WellBodies
extends RefCounted

const PLANET := preload("res://scene/vfx/planet.tscn")
const STAR := preload("res://scene/vfx/star.tscn")


static func instantiate_body(definition: Resource, frozen: bool) -> Node2D:
	var result: Node2D
	if definition is WellPlanetDef:
		var planet := PLANET.instantiate() as SpacePlanet
		planet.body_diameter = definition.diameter
		definition.appearance.apply_to(planet, frozen)
		result = planet
	else:
		var star := STAR.instantiate() as SpaceStar
		star.body_diameter = definition.diameter
		definition.apply_to(star, frozen)
		result = star
	if frozen: result.set_process(false)
	result.set_meta("body_id", definition.id)
	return result

#include "combat_candidate_query.h"
#include "npc_controller.h"
#include "projectile_draw_builder.h"
#include "projectile_simulation.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>

static void initialize_combat(godot::ModuleInitializationLevel level) {
	if (level == godot::MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(ProjectileDrawBuilder);
		GDREGISTER_CLASS(ProjectileSimulation);
		GDREGISTER_CLASS(CombatCandidateQuery);
		GDREGISTER_CLASS(NpcController);
	}
}

static void uninitialize_combat(godot::ModuleInitializationLevel) {}

extern "C" {
GDExtensionBool GDE_EXPORT combat_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
											   GDExtensionClassLibraryPtr library,
											   GDExtensionInitialization *initialization) {
	godot::GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
	init.register_initializer(initialize_combat);
	init.register_terminator(uninitialize_combat);
	init.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
}

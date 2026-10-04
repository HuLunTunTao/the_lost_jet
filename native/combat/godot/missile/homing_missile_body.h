#pragma once
#include <godot_cpp/classes/character_body2d.hpp>
#include <godot_cpp/classes/script.hpp>
#include <godot_cpp/variant/dictionary.hpp>

// 节点仍由场景树拥有；保留逐节点物理顺序，不引入每帧 GDScript→C++ 包装调用。
class HomingMissileBody : public godot::CharacterBody2D {
	GDCLASS(HomingMissileBody, godot::CharacterBody2D)
	double _life = 0.0;
	double _speed = 0.0;
	double _turn_rate = 0.0;
	double _padding = 0.0;
	int64_t _team = 0;
	uint64_t _target_id = 0;
	bool _exploded = false;
	bool _configured = false;
	bool _stepping = false;
	bool _logic_optimized = false;
	godot::Ref<godot::Script> _target_script;
	bool _target_is_combatant = false;
	bool _target_is_ship = false;
	godot::Object *live_target();

protected:
	static void _bind_methods();

public:
	bool configure_motion(const godot::Dictionary &parameters);
	void _physics_process(double delta) override;
	// 差分夹具也走相同入口；重入不推进第二次模拟。
	void step(double delta);
	double get_lifetime() const;
	void set_lifetime(double value);
	double get_speed() const;
	void set_speed(double value);
	int64_t get_team_id() const;
	void set_team_id(int64_t value);
	godot::Variant get_target() const;
	void set_target(const godot::Variant &value);
	bool get_exploded() const;
};

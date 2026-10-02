#pragma once

#include <array>
#include <cstdint>
#include <godot_cpp/classes/physics_ray_query_parameters2d.hpp>
#include <godot_cpp/classes/random_number_generator.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <memory>

// 主线程驾驶员决策；跨帧实体仅保存 ObjectID，场景与武器仍由现有脚本执行。
class NpcController : public godot::RefCounted {
	GDCLASS(NpcController, godot::RefCounted)
public:
	struct Impl;

private:
	std::unique_ptr<Impl> _impl;

protected:
	static void _bind_methods();

public:
	NpcController();
	~NpcController();
	bool setup(godot::Object *profile, godot::Object *rng, const godot::String &initial);
	bool poll(godot::Object *ship, godot::Object *context, godot::Object *command, double delta, bool block_beams);
	void notify_hit();
	bool transition(const godot::String &state);
	godot::Dictionary inspect() const;
};

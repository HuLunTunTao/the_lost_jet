#pragma once
#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/classes/script.hpp>
#include <godot_cpp/classes/shape2d.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <vector>

namespace npc {
using godot::Object;
using godot::Transform2D;
using godot::Vector2;
// 当次调用借用 Node 指针；持久状态只存引擎句柄，不持有活动场景节点。
Object *resolve(uint64_t id);
uint64_t id(Object *o);
bool kind(Object *o, const char *name);
Object *live(Object *o);
Vector2 position(Object *o);
Vector2 velocity(Object *o);
Vector2 facing(Object *o);
double number(Object *o, const char *key, double fallback = 0.0);
int64_t integer(Object *o, const char *key, int64_t fallback = 0);
bool boolean(Object *o, const char *key);
Object *object(Object *o, const char *key);
Object *roster(Object *ship);
Object *nav_grid(Object *ship);
Object *host_building(Object *target);
struct Shape {
	godot::Ref<godot::Shape2D> shape;
	Transform2D xf;
};
struct Surface {
	Vector2 closest;
	Vector2 normal = Vector2(1, 0);
	double sdf = 0.0;
};
std::vector<Shape> shapes(Object *body);
Shape primary(Object *body);
double half_extent(const Shape &s);
double extent(Object *body);
Surface query(const Shape &s, Vector2 from, double inflate);
Surface query_body(Object *body, Vector2 from, double inflate);
Vector2 ray_surface(const Shape &s, Vector2 origin, Vector2 direction, double inflate);
bool blocked_building(Object *ship, Object *target, Object *building);
Object *blocker(Object *ship, Object *target);
Vector2 approach(Object *ship, Object *target, Vector2 goal, Object *grid);
} // namespace npc

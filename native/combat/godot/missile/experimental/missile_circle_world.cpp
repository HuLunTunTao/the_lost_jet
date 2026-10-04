#include "godot/missile/experimental/missile_circle_world.h"
#include "core/circle_sweep.h"
#include "godot/shared/combat_support.h"
#include <algorithm>
#include <cmath>
#include <godot_cpp/classes/area2d.hpp>
#include <godot_cpp/classes/capsule_shape2d.hpp>
#include <godot_cpp/classes/circle_shape2d.hpp>
#include <godot_cpp/classes/collision_object2d.hpp>
#include <godot_cpp/classes/convex_polygon_shape2d.hpp>
#include <godot_cpp/classes/physics_server2d.hpp>
#include <godot_cpp/classes/rectangle_shape2d.hpp>
#include <godot_cpp/classes/world2d.hpp>
#include <limits>

using namespace godot;

void MissileCircleWorld::added(Node *node) {
	if (auto *body = Object::cast_to<CollisionObject2D>(node)) {
		if (!Object::cast_to<Area2D>(body)) {
			const uint64_t id = body->get_instance_id();
			if (std::find(_registry.begin(), _registry.end(), id) == _registry.end()) {
				_registry.push_back(id);
				_dirty = true;
			}
		}
	}
}
void MissileCircleWorld::removed(Node *node) {
	if (!node) {
		return;
	}
	const uint64_t id = node->get_instance_id();
	_registry.erase(std::remove(_registry.begin(), _registry.end(), id), _registry.end());
	_dirty = true;
}
void MissileCircleWorld::initialize(Node *root) {
	_registry.clear();
	_dirty = true;
	if (!root) {
		return;
	}
	std::vector<Node *> pending{root};
	while (!pending.empty()) {
		Node *node = pending.back();
		pending.pop_back();
		added(node);
		for (int i = 0; i < node->get_child_count(); ++i) {
			pending.push_back(node->get_child(i));
		}
	}
}
void MissileCircleWorld::invalidate() {
	_dirty = true;
}
void MissileCircleWorld::rebuild(Node2D *host) {
	++_snapshots;
	_dirty = false;
	_complete = true;
	_extent = 0.0;
	_bodies.clear();
	_lookup.clear();
	_index.clear();
	auto *server = PhysicsServer2D::get_singleton();
	const RID space = host->get_world_2d()->get_space();
	for (uint64_t id : _registry) {
		auto *node = Object::cast_to<CollisionObject2D>(ObjectDB::get_instance(id));
		if (!node || (node->get_collision_layer() & 6) == 0 || server->body_get_space(node->get_rid()) != space) {
			continue;
		}
		const Variant value = server->body_get_state(node->get_rid(), PhysicsServer2D::BODY_STATE_TRANSFORM);
		if (value.get_type() != Variant::TRANSFORM2D) {
			_complete = false;
			return;
		}
		const Transform2D body_xf = value;
		const Vector2 origin = body_xf.get_origin();
		if (!origin.is_finite() || id > INT64_MAX) {
			_complete = false;
			return;
		}
		Body body;
		body.id = id;
		int64_t accounted = 0;
		for (int32_t signed_owner : node->get_shape_owners()) {
			// Godot的owner ID以uint32存储、PackedInt32Array传递，保留位模式。
			const auto owner = static_cast<uint32_t>(signed_owner);
			const int count = node->shape_owner_get_shape_count(owner);
			accounted += count;
			if (node->is_shape_owner_disabled(owner)) {
				continue;
			}
			const Transform2D xf = body_xf * node->shape_owner_get_transform(owner);
			if (!xf[0].is_finite() || !xf[1].is_finite() || !xf[2].is_finite()) {
				_complete = false;
				return;
			}
			for (int i = 0; i < count; ++i) {
				const Ref<Shape2D> shape = node->shape_owner_get_shape(owner, i);
				Shape item;
				item.center = xf.get_origin();
				Vector2 extent;
				if (auto *circle = Object::cast_to<CircleShape2D>(shape.ptr())) {
					const double radius = circle->get_radius();
					extent = Vector2(npc::to_real(radius * std::hypot(xf[0].x, xf[1].x)),
									 npc::to_real(radius * std::hypot(xf[0].y, xf[1].y)));
					const double sx = xf[0].length(), sy = xf[1].length();
					// 圆仅支持等比、正交变换；椭圆/剪切走完整引擎路径。
					item.circle = sx > 0 && std::abs(sx - sy) <= 1e-6 * sx &&
								  std::abs(double(xf[0].dot(xf[1]))) <= 1e-6 * sx * sy;
					item.radius = radius * sx;
				} else if (auto *rectangle = Object::cast_to<RectangleShape2D>(shape.ptr())) {
					const Vector2 half = rectangle->get_size() * 0.5f;
					extent = Vector2(std::abs(xf[0].x) * half.x + std::abs(xf[1].x) * half.y,
									 std::abs(xf[0].y) * half.x + std::abs(xf[1].y) * half.y);
				} else if (auto *capsule = Object::cast_to<CapsuleShape2D>(shape.ptr())) {
					const double half_y = std::max(double(capsule->get_height()) * 0.5, double(capsule->get_radius()));
					extent =
						Vector2(npc::to_real(std::abs(xf[0].x) * capsule->get_radius() + std::abs(xf[1].x) * half_y),
								npc::to_real(std::abs(xf[0].y) * capsule->get_radius() + std::abs(xf[1].y) * half_y));
				} else if (auto *polygon = Object::cast_to<ConvexPolygonShape2D>(shape.ptr())) {
					const auto points = polygon->get_points();
					if (points.is_empty()) {
						_complete = false;
						return;
					}
					for (const Vector2 point : points) {
						const Vector2 offset = xf.xform(point) - item.center;
						if (!point.is_finite() || !offset.is_finite()) {
							_complete = false;
							return;
						}
						extent.x = std::max(extent.x, std::abs(offset.x));
						extent.y = std::max(extent.y, std::abs(offset.y));
					}
				} else {
					_complete = false;
					return;
				}
				item.circle = item.circle && !node->is_shape_owner_one_way_collision_enabled(owner);
				item.minimum = item.center - extent;
				item.maximum = item.center + extent;
				if (!item.center.is_finite() || !extent.is_finite() || extent.x < 0 || extent.y < 0 ||
					!std::isfinite(item.radius)) {
					_complete = false;
					return;
				}
				_extent = std::max(_extent, double((item.center - origin).length()) + double(extent.length()) + 1.0);
				body.shapes.push_back(item);
			}
		}
		// 未归属Node形状owner的直接Server形状不能悄悄漏掉。
		if (accounted != server->body_get_shape_count(node->get_rid())) {
			_complete = false;
			return;
		}
		if (body.shapes.empty()) {
			continue;
		}
		const double x = std::floor(double(origin.x) / combat::CombatCandidateIndex::CELL_SIZE);
		const double y = std::floor(double(origin.y) / combat::CombatCandidateIndex::CELL_SIZE);
		if (x < INT32_MIN || x > INT32_MAX || y < INT32_MIN || y > INT32_MAX ||
			!_index.append({static_cast<int32_t>(x), static_cast<int32_t>(y)}, static_cast<int64_t>(id))) {
			_complete = false;
			return;
		}
		_lookup[id] = _bodies.size();
		_bodies.push_back(std::move(body));
	}
}

bool MissileCircleWorld::trace(Node2D *host, uint64_t frame, Vector2 from, Vector2 travel, uint64_t owner,
							   double &fraction, uint64_t &collider) {
	if (_dirty || frame != _frame) {
		rebuild(host);
		_frame = frame;
	}
	const Vector2 to = from + travel;
	constexpr double PADDING = 4.08; // 4px弹圆 + 原CharacterBody默认0.08接触余量；新CCD契约。
	if (!_complete || !_index.query({from.x, from.y}, _extent + PADDING + double(travel.length()), _candidates)) {
		++_fallback;
		return false;
	}
	fraction = 1.0;
	collider = 0;
	const Vector2 minimum(std::min(from.x, to.x) - npc::to_real(PADDING),
						  std::min(from.y, to.y) - npc::to_real(PADDING));
	const Vector2 maximum(std::max(from.x, to.x) + npc::to_real(PADDING),
						  std::max(from.y, to.y) + npc::to_real(PADDING));
	_candidate_count += _candidates.size();
	for (int64_t signed_id : _candidates) {
		const auto id = static_cast<uint64_t>(signed_id);
		if (id == owner) {
			continue;
		}
		const auto found = _lookup.find(id);
		if (found == _lookup.end() || found->second >= _bodies.size()) {
			++_fallback;
			return false;
		}
		const Body &body = _bodies[found->second];
		for (const Shape &shape : body.shapes) {
			if (shape.maximum.x < minimum.x || shape.minimum.x > maximum.x || shape.maximum.y < minimum.y ||
				shape.minimum.y > maximum.y) {
				continue;
			}
			if (!shape.circle) {
				++_fallback;
				++_complex;
				return false;
			}
			const auto hit = combat::circle_sweep(from.x, from.y, to.x, to.y, shape.center.x, shape.center.y,
												  shape.radius + PADDING);
			if (hit.status == combat::CircleSweepStatus::OVERLAP || hit.status == combat::CircleSweepStatus::INVALID) {
				++_fallback;
				++_overlap;
				return false;
			}
			if (hit.status == combat::CircleSweepStatus::HIT &&
				(hit.fraction < fraction || (hit.fraction == fraction && (collider == 0 || id < collider)))) {
				fraction = hit.fraction;
				collider = id;
			}
		}
	}
	++_native;
	return true;
}
Dictionary MissileCircleWorld::stats(bool reset) {
	Dictionary out;
	out["native_steps"] = _native;
	out["fallback_steps"] = _fallback;
	out["overlap_fallback"] = _overlap;
	out["complex_fallback"] = _complex;
	out["snapshots"] = _snapshots;
	out["candidate_count"] = _candidate_count;
	if (reset) {
		_native = _fallback = _overlap = _complex = _snapshots = _candidate_count = 0;
	}
	return out;
}

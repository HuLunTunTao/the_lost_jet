#include "godot/shared/interface_names.h"
#include <memory>

namespace npc {
namespace {
std::unique_ptr<Symbols> names;
} // namespace
void initialize_symbols() {
	names = std::make_unique<Symbols>();
}
void clear_symbols() {
	names.reset();
}
const Symbols &symbols() {
	// 仅供模块内部使用：SCENE 初始化先于对象注册，清理时停止访问引擎接口。
	return *names;
}
} // namespace npc

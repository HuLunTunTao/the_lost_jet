class_name KnowledgeRef
extends RefCounted

const KINDS := ["well","star","planet","station","gate","company","military","person","faction","commodity","ship","weapon","lore","mechanic"]

static func key(kind: String, id: String, scope := "") -> String:
	if kind not in KINDS or id.is_empty() or (kind in ["star","planet","gate"]) != (not scope.is_empty()):
		return ""
	return kind + "/" + (scope.uri_encode() + "/" if not scope.is_empty() else "") + id.uri_encode()

static func parse(value: String) -> PackedStringArray:
	var parts := value.split("/", true)
	if parts.size() < 2 or parts.size() > 3: return []
	for i in range(1, parts.size()):
		parts[i] = parts[i].uri_decode()
	var canonical := key(parts[0], parts[-1], parts[1] if parts.size() == 3 else "")
	return parts if canonical == value else PackedStringArray()

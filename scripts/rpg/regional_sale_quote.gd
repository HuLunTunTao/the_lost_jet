class_name RegionalSaleQuote
extends RefCounted

var ok := false
var well: StringName
var treasury: String
var holder: StringName
var term := 0
var version := 0
var rate := 0
var gross := 0
var tax := 0
var net := 0
var retained := 0
var share := 0

func signature() -> Array:
	return [well, holder, term, version, rate, gross, tax]

func snapshot() -> Dictionary:
	return {"well":well,"treasury":treasury,"holder":holder,"term":term,"version":version,
		"rate":rate,"gross":gross,"tax":tax,"net":net,"retained":retained,"share":share}

class_name GovernanceMoney
extends RefCounted

static func amount(value: int) -> String:
	var src := str(absi(value))
	var out := ""
	for i in src.length():
		if i > 0 and (src.length() - i) % 3 == 0:
			out += ","
		out += src[i]
	return ("-" if value < 0 else "") + out + " Cr"

static func percent(bps: int) -> String:
	return "%d%%" % floori(bps/100.0)

static func risk(level: int) -> String:
	return ["○ ○ ○  低","◆ ○ ○  中","◆ ◆ ○  高"][clampi(level,0,2)]

static func request(id: StringName, term := 0, company: StringName = &"", page: StringName = &"") -> TabletOpenRequest:
	var result := TabletOpenRequest.new(&"governance",&"link",id)
	result.well_id = id
	result.term_id = term
	result.company_id = company
	result.page = page
	return result

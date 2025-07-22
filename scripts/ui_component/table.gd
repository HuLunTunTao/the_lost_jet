extends Node2D

@export_category("参数")
## 列宽
@export var col_widths := [50,60,60,200]
## 行高
@export var line_height := 20.0
## 数据
@export var data = [
	["序号","姓名","性别","年龄"],
	["1","张三","男","32"],
	["2","李四","男","33"],
	["3","王五","男","34"],
	["4","巽星石","男","34000000000000000000"],
	["5","翼星石","男","34000000000000000000"],
	["6","羿星石","男","34000000000000000000"],
	["7","粪星石","男","34000000000000000000"],
	["8","龚星石","男","34000000000000000000"],
]

@export_category("风格")
## 字体
@export var font = ThemeDB.fallback_font
## 背景色
@export var bg_color:= Color.WHITE
## 表头背景色
@export var th_bg_color:= Color.AQUAMARINE
## 字色
@export var font_color:= Color.BLACK
## 边框色
@export var border_color:= Color.DARK_GRAY
## 内边距
@export var padding := 5.0
## 字体大小
@export var font_size := 16
## 绘制横向边框
@export var border_x := true
## 绘制纵向边框
@export var border_y := true
## 背景
@export var bg := true
@export var align := HORIZONTAL_ALIGNMENT_LEFT

var pos := Vector2(0,0)                # 绘制位置 - 表格左上角点

func _ready() -> void:
	line_height += padding * 2

func draw_x(paded_widths, width, height):
	if border_x: draw_line(pos,pos + Vector2(width,0),border_color,1)  # 顶部线
	for l in  data.size(): # 遍历数据行
		var width_now := 0.0
		for i in data[l].size(): # 遍历数据列
			# 构造TextLine
			var text = TextLine.new()
			text.add_string(data[l][i],font,font_size)
			text.width = col_widths[i]
			text.alignment = align
			# 绘制
			text.draw(get_canvas_item(),pos + Vector2(width_now + padding,(line_height) * l + padding),font_color)
			width_now += paded_widths[i]
		if border_x: draw_line(pos+Vector2(0,line_height * (l+1)),pos + Vector2(width,line_height * (l+1)),border_color,1)

## 绘制竖线
func draw_bordor_y(paded_widths, width, height):
	var width_now := 0.0
	for i in paded_widths.size() + 1:
		var a1 = pos +Vector2(width_now,0)
		var a2 = a1 + Vector2(0,line_height * data.size())
		draw_line(a1,a2,border_color,1)
		if i < paded_widths.size(): width_now += paded_widths[i]

func _draw() -> void:
	var paded_widths = col_widths.map(func (n): return n + padding * 2)
	var width = paded_widths.reduce(func (sum, now): return sum + now)
	var height = line_height * data.size()
	if bg:
		# 背景矩形
		draw_rect(Rect2(pos,Vector2(width,height)),bg_color)
		# 表头矩形
		draw_rect(Rect2(pos,Vector2(width,line_height)),th_bg_color)
	draw_x(paded_widths, width, height)
	if border_y: draw_bordor_y(paded_widths, width, height)

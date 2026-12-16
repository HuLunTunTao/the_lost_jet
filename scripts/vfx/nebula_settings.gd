class_name NebulaSettings
extends Resource

## 关闭时保留配色，不采样云层。
@export var enabled: bool = false
## 星云主色，亮部会向浅色过渡。
@export_color_no_alpha var tint: Color = Color("#589de8")
## 云层发光强度，0 表示不可见。
@export_range(0.0, 1.0, 0.01) var strength: float = 0.4
## 云团相对大小，数值越大，云团越宽。
@export_range(0.5, 2.0, 0.05) var cloud_scale: float = 1.0


func apply_to(mat: ShaderMaterial) -> void:
	var active := enabled and strength > 0.0
	mat.set_shader_parameter("nebula_strength", clampf(strength, 0.0, 1.0) if active else 0.0)
	mat.set_shader_parameter("nebula_tint", tint)
	mat.set_shader_parameter("nebula_scale", clampf(cloud_scale, 0.5, 2.0))
	if active and mat.get_shader_parameter("nebula_noise") == null:
		mat.set_shader_parameter("nebula_noise", load("res://resource/shader/space/nebula_noise.tres"))

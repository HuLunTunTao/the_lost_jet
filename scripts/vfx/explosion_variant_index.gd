class_name ExplosionVariantIndex
extends Resource

## 烘焙产物清单：网格精灵表 PNG + 帧元数据。
## sheet_columns 限制单张纹理宽度 ≤8192，避免 GL Compatibility 黑块。

@export var variant_paths: PackedStringArray = PackedStringArray()
@export var frame_count: int = 150
@export var fps: float = 60.0
@export var frame_size: int = 256
@export var sheet_columns: int = 16

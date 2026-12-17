class_name TabletArtwork
extends Resource

## 同一张插画的透明图层，按 SVG 绘制顺序打包。
@export var atlas: Texture2D
## 原始 1200 × 300 画布坐标、图集区域和由外至内的动效组。
@export var layers: Array = []

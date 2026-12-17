extends RefCounted

## 只在已发布实体正式更换 ID 时添加旧键到新键；改显示名不需要迁移。
const REDIRECTS: Dictionary = {}

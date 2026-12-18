class_name RegionalReceiptPanel
extends PanelContainer

signal region_requested(id: StringName)

var target: StringName

func _ready() -> void:
	%TaxToggle.pressed.connect(func(): %Allocation.visible = not %Allocation.visible)
	%Collector.pressed.connect(func(): region_requested.emit(target))

func bind(data: Dictionary, collector: String) -> void:
	target = data.get("well", &"")
	%Gross.text = GovernanceMoney.amount(data.get("gross",0))
	%Tax.text = GovernanceMoney.amount(-int(data.get("tax",0)))
	var rate: int = data.get("rate",0)
	%TaxToggle.text = "免税" if rate == 0 else "商品交易税  " + GovernanceMoney.percent(rate) + "  ▾"
	%Collector.text = collector + " 〉" if not collector.is_empty() else "查看地区 〉"
	%Collector.disabled = target.is_empty()
	%Net.text = GovernanceMoney.amount(data.get("net",0))
	(%Split as FiscalSplit).bind(int(data.get("retained",0)),int(data.get("share",0)))

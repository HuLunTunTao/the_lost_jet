class_name FiscalSplit
extends VBoxContainer

func bind(retained: int, share: int) -> void:
	var total := retained + share
	%Split.value = 100.0 * retained / total if total else 0.0
	%PublicCash.text = GovernanceMoney.amount(retained)
	%PrivateCash.text = GovernanceMoney.amount(share)
	%Split.modulate = Color.WHITE if total else Color(0.30, 0.35, 0.45, 0.65)

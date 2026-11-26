extends RefCounted
## Stack-based inventory: item id -> quantity. All item rules (category,
## stacking, value, use effects) come from the item definitions in DB.

signal changed

var items: Dictionary = {}


func add(id: String, qty: int = 1) -> int:
	if qty <= 0:
		return 0
	var def: Dictionary = DB.item(id)
	if def.is_empty():
		push_warning("Inventory.add: unknown item '%s'" % id)
		return 0
	var max_stack := int(def.get("max_stack", 99))
	var current := int(items.get(id, 0))
	var added := mini(qty, max_stack - current)
	if added <= 0:
		return 0
	items[id] = current + added
	changed.emit()
	return added


func remove(id: String, qty: int = 1) -> bool:
	var current := int(items.get(id, 0))
	if current < qty:
		return false
	if current == qty:
		items.erase(id)
	else:
		items[id] = current - qty
	changed.emit()
	return true


func count(id: String) -> int:
	return int(items.get(id, 0))


func has(id: String, qty: int = 1) -> bool:
	return count(id) >= qty


## Item ids, optionally filtered by category, sorted by category then name.
func list(category := "") -> Array:
	var out: Array = []
	for id in items:
		if category == "" or str(DB.item(id).get("category", "")) == category:
			out.append(id)
	out.sort_custom(func(a, b):
		var da: Dictionary = DB.item(a)
		var db_: Dictionary = DB.item(b)
		var ca := str(da.get("category", ""))
		var cb := str(db_.get("category", ""))
		if ca != cb:
			return ca < cb
		return str(da.get("name", a)) < str(db_.get("name", b))
	)
	return out


func to_dict() -> Dictionary:
	return items.duplicate()


func from_dict(d: Dictionary) -> void:
	items.clear()
	for id in d:
		if DB.items.has(id):
			items[id] = int(d[id])
	changed.emit()

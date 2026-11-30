@tool
class_name TerrainModFormula
extends BiomeTerrainModifier
## Modificador livre baseado em Expression (compilada 1x no prepare_for_seed):
## Permite escrever formulas matematicas arbitrarias no Inspector do .tres sem criar novo script .gd!
## Variaveis disponiveis: x, z, d_cell, n_fbm, n_canyon, n_spire, n_terrace, floor_y, base_depth

static var _input_names: PackedStringArray = PackedStringArray([
	"x", "z", "d_cell", "n_fbm", "n_canyon", "n_spire", "n_terrace", "floor_y", "base_depth"
])

@export_multiline var formula_expression: String = "sin(x * 0.025) * cos(z * 0.025) * 14.0"

var _expr: Expression = null
var _compiled_src: String = ""
var _is_valid_expr: bool = false


func prepare_for_seed(_world_seed: int) -> void:
	_compile_if_needed()


func _compile_if_needed() -> void:
	if _expr != null and _compiled_src == formula_expression:
		return
	_compiled_src = formula_expression
	_expr = Expression.new()
	var err: Error = _expr.parse(formula_expression, _input_names)
	_is_valid_expr = (err == OK)


func apply(ctx: BiomeTerrainContext) -> void:
	if not enabled or formula_expression.is_empty():
		return
	_compile_if_needed()
	if not _is_valid_expr or _expr == null:
		return
	var args: Array = [
		ctx.world_x,
		ctx.world_z,
		ctx.dist_to_cell_center,
		ctx.n_fbm,
		ctx.n_canyon,
		ctx.n_spire,
		ctx.n_terrace,
		ctx.floor_y,
		ctx.base_depth,
	]
	var res: Variant = _expr.execute(args, null, false)
	if not _expr.has_execute_failed() and (res is float or res is int):
		ctx.floor_y = _combine_height(ctx.floor_y, float(res), ctx.custom_mask_a)

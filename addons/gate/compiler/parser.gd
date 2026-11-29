@tool
class_name GateParser
extends "res://addons/gate/compiler/parser_expr.gd"

## Parser layer 4: statements, declarations, and the module.
##
## Anything this cannot decompose is kept as source text and re-emitted verbatim,
## so an unfamiliar GDScript construct degrades to pass-through, not an error.


func parse(tokens: Array, source: String, diags: GateDiagnostics) -> GateAST._Module:
	diagnostics = diags
	_toks = tokens
	_i = 0
	_lines = source.split("\n")
	_panic = false
	_saw_nullable = false
	_saw_alias = false
	_saw_gate_type = false
	_bodyless_func_line = -1
	_alias_names = {}
	_names_scanned = false
	_generic_names = {}
	_templates_scanned = false
	_templates = {}
	_seed_aliases()
	_report_godot_reserved_names()
	_report_generic_calls_without_type_arguments()

	var mod: GateAST._Module = GateAST._Module.new()
	_skip_newlines()
	var seen_a_member: bool = false
	while not _at_end():
		# A bare `;` is an empty statement, but only once the file has opened with a real one
		# (`extends` included). A leading `;` is still refused, matching a real reload().
		if seen_a_member and _check_op(";"):
			while _match_op(";"):
				pass
			_skip_newlines()
			continue
		if not seen_a_member and _check_op(";"):
			_err("unexpected token ';'")
			while _match_op(";"):
				pass
			_skip_newlines()
			continue
		var before: int = diags.error_count()
		var m: GateAST._Stmt = _parse_module_member(mod)
		if m != null:
			mod.members.append(m)
		_drain_extras(mod.members)
		_drain_hoisted(mod.members)
		_expect_stmt_end(before)
		while _match_op(";"):
			if _at_stmt_end():
				break
			if _check_op(";"):
				continue   # a doubled `;;` is an empty statement, not leftover text
			var before2: int = diags.error_count()
			var m2: GateAST._Stmt = _parse_module_member(mod)
			if m2 != null:
				mod.members.append(m2)
			_drain_extras(mod.members)
			_drain_hoisted(mod.members)
			_expect_stmt_end(before2)
		_skip_newlines()
		seen_a_member = true
	mod.generic_uses = _generic_uses
	mod.uses_nullable = _saw_nullable
	mod.has_aliases = _saw_alias
	mod.uses_gate_types = _saw_gate_type
	return mod

const FILE_ANNOTATIONS := ["tool", "icon", "static_unload", "abstract"]


func _annotation_is_file_level() -> bool:
	var name: String = _cur().value.substr(1)
	if not FILE_ANNOTATIONS.has(name):
		return false
	if name != "abstract":
		return true
	var i: int = _i + 1
	while i < _toks.size():
		var t: GateLexer._Token = _toks[i]
		if t.type == GateLexer._T.NEWLINE or t.type == GateLexer._T.COMMENT or t.type == GateLexer._T.ANNOTATION:
			i += 1
			continue
		return not (t.is_kw("class") or t.is_kw("func") or t.is_kw("static"))
	return true


const GODOT_RESERVED_NAMES := {"namespace": true, "trait": true}


func _report_godot_reserved_names() -> void:
	for i in _toks.size():
		var t: GateLexer._Token = _toks[i]
		if t.type != GateLexer._T.KEYWORD or not GODOT_RESERVED_NAMES.has(t.value):
			continue
		var j: int = i + 1
		while j < _toks.size() and _toks[j].type == GateLexer._T.COMMENT:
			j += 1
		if j < _toks.size() and _is_name_token(_toks[j]):
			continue
		diagnostics.error(
			"'%s' is a reserved word in GDScript, so it cannot be a name" % t.value,
			t.line, t.col,
			("GATE writes the name through unchanged and Godot then refuses the file. "
			+ "Other GATE keywords - `struct`, `interface`, `requires`, `implements` - "
			+ "are not reserved by Godot and stay usable as names; these two are. "
			+ "Rename it."))


func _report_generic_calls_without_type_arguments() -> void:
	var generic: Dictionary = {}
	var plain: Dictionary = {}
	for i in _toks.size() - 2:
		var t: GateLexer._Token = _toks[i]
		if not (t.type == GateLexer._T.KEYWORD and t.value == "func"):
			continue
		if _toks[i + 1].type != GateLexer._T.IDENT:
			continue
		if _toks[i + 2].is_op("<"):
			generic[_toks[i + 1].value] = true
		elif _toks[i + 2].is_op("("):
			plain[_toks[i + 1].value] = true
	if generic.is_empty():
		return
	for i in _toks.size() - 1:
		var t2: GateLexer._Token = _toks[i]
		if t2.type != GateLexer._T.IDENT or not generic.has(t2.value) or plain.has(t2.value):
			continue
		if not _toks[i + 1].is_op("("):
			continue
		if i > 0 and (_toks[i - 1].is_op(".") or _toks[i - 1].is_op("?.")
				or (_toks[i - 1].type == GateLexer._T.KEYWORD and _toks[i - 1].value == "func")):
			continue
		diagnostics.error(
			"'%s' is generic, so a call has to name its type arguments" % t2.value,
			t2.line, t2.col,
			("GATE does not infer them: write `%s<int>(...)` with the arguments the call "
				% t2.value
			+ "needs. Written bare, `%s` is a call to some other function of that name, "
				% t2.value
			+ "and there is none - the generated code would name a function nobody wrote."))


func _parse_module_member(mod: GateAST._Module) -> GateAST._Stmt:
	if _check(GateLexer._T.ANNOTATION) and _annotation_is_file_level():
		var fa: GateAST._Annotation = _parse_one_annotation()
		if fa != null:
			mod.header_annotations.append(fa)
			if fa.name == "tool":
				mod.is_tool = true
		if _check_kw("class_name") or _check_kw("extends") \
				or (_check(GateLexer._T.ANNOTATION) and _annotation_is_file_level()):
			return _parse_module_member(mod)   # `@tool @icon(...) class_name X extends Y` on one line
		_skip_newlines()
		return null

	if _check(GateLexer._T.COMMENT):
		var c: GateAST._CommentStmt = GateAST._CommentStmt.new()
		c.text = _advance().value
		return c

	if _check_kw("class_name"):
		var cn_tok: GateLexer._Token = _advance()
		mod.class_name_line = cn_tok.line
		if _at_name():
			mod.class_name_decl = _advance().value
		if _check_op("<"):
			_err("a file's own class_name cannot be generic",
				("Godot allows one class_name per file, so `class_name %s<...>` cannot work "
				+ "however it is spelled - write `@global class %s<...>:` inside the file "
				+ "instead, and drop this class_name line") % [mod.class_name_decl, mod.class_name_decl])
			_advance()
			var depth: int = 1
			while not _at_end() and depth > 0:
				if _check_op("<"): depth += 1
				elif _check_op(">"): depth -= 1
				_advance()
		if _match_op(","):
			if _check(GateLexer._T.STRING): mod.icon = _advance().value
		if _check_kw("extends"):
			mod.extends_line = _advance().line
			mod.extends_type = _parse_extends_type()
		return null

	if _check_kw("extends"):
		mod.extends_line = _advance().line
		mod.extends_type = _parse_extends_type()
		return null

	return _parse_member()


func _parse_one_annotation() -> GateAST._Annotation:
	if not _check(GateLexer._T.ANNOTATION):
		return null
	var t: GateLexer._Token = _advance()
	var a: GateAST._Annotation = GateAST._Annotation.new()
	a.name = t.value.substr(1)
	a.at(t.line, t.col)
	_check_annotation_name(a)
	if _check_op("("):
		_advance()
		_skip_newlines()
		while not _at_end() and not _check_op(")"):
			var before: int = _i
			a.args.append(_parse_expr())
			_skip_newlines()
			if not _match_op(","):
				break
			_skip_newlines()
			if _i == before:
				break  # no progress: malformed input, let recovery take over
		_match_op(")")
	return a


func _parse_annotations() -> Array:
	var out: Array = []
	while _check(GateLexer._T.ANNOTATION):
		var a: GateAST._Annotation = _parse_one_annotation()
		if a == null:
			break
		out.append(a)
		_skip_newlines()
	return out


## GATE's own annotations. Godot does not know the names, so one that reaches the
## output makes a file it refuses.
const STANDALONE_ANNOTATIONS := ["warning_ignore_start", "warning_ignore_restore",
	"tool", "icon", "static_unload"]


func _reject_dangling_annotations(annotations: Array) -> bool:
	var found: bool = false
	for a in annotations:
		var an: GateAST._Annotation = a as GateAST._Annotation
		if STANDALONE_ANNOTATIONS.has(an.name):
			continue
		var hint: String = "remove it, or move it onto a `class` at file scope" \
			if an.name == "global" \
			else "an annotation describes the declaration below it: add one, or remove it"
		diagnostics.error("'@%s' has nothing to apply to" % an.name, an.line, an.col, hint)
		found = true
	return found


## An annotation describes the declaration below it, and a blanked line produces no
## token, so when `@if` compiles that declaration out the annotation simply becomes
## adjacent to the next one and describes that instead: an `@export` the source never
## wrote, persisted into every scene holding the script, or an `@rpc` making an
## unintended function remotely callable. An `@if` whose `@endif` both sit between the
## annotation and the declaration it bound to is the proof: had that span contributed
## any token, the declaration would be inside it rather than after it. A frame the
## annotation itself sits inside is not one, which is what keeps a conditional
## annotation (`@if W` / `@export` / `@endif` / `var x`) working.
func _annotation_target_dropped(annotations: Array) -> bool:
	if annotations.is_empty() or blanked_lines.is_empty():
		return false
	var last: GateAST._Annotation = annotations[annotations.size() - 1]
	var decl_line: int = _cur().line
	if decl_line <= last.line:
		return false
	var closed: bool = false
	for k in blanked_lines:
		var at: int = int(k)
		if at < 0 and -at > last.line and int(blanked_lines[k]) < decl_line:
			closed = true
			break
	if not closed:
		return false
	var first: GateAST._Annotation = annotations[0]
	diagnostics.error("'@%s' describes a declaration that @if compiled out" % first.name,
		first.line, first.col,
		"an annotation describes the declaration below it, and that one was dropped by "
		+ "@if, so this would silently describe the next declaration instead. Move the "
		+ "annotation inside the @if block.")
	return true


## `@global` is GATE's own; it is consumed here, not passed through to the output.
func _take_global(cd: GateAST._ClassDecl) -> void:
	for i in range(cd.annotations.size() - 1, -1, -1):
		if (cd.annotations[i] as GateAST._Annotation).name == "global":
			cd.is_global = true
			cd.annotations.remove_at(i)


func _parse_member() -> GateAST._Stmt:
	var start_line: int = _cur().line
	if _check(GateLexer._T.INDENT):
		if _stray_indent():
			return null
		return _raw_block()
	var annotations: Array = _parse_annotations()
	# Annotations that close a block have nothing to attach to; keep them as they are.
	if not annotations.is_empty() and (_check(GateLexer._T.DEDENT) or _at_end()):
		if _reject_dangling_annotations(annotations):
			return null
		var lone: GateAST._AnnotatedStmt = GateAST._AnnotatedStmt.new()
		lone.at(start_line, 0)
		lone.annotations = annotations
		return lone

	if _annotation_target_dropped(annotations):
		annotations = []

	var visibility: String = ""
	var is_static: bool = false
	var is_abstract: bool = false
	var is_virtual: bool = false
	var is_override: bool = false
	var is_final: bool = false

	while true:
		if _check_kw("pub"): _advance(); visibility = "pub"
		elif _check_kw("priv"): _advance(); visibility = "priv"
		elif _check_kw("static"): _advance(); is_static = true
		elif _check_kw("abstract") and _abstract_is_modifier(): _advance(); is_abstract = true
		elif _check_kw("virtual"): _advance(); is_virtual = true
		elif _check_kw("override"): _advance(); is_override = true
		elif _check_kw("final"): _advance(); is_final = true
		elif visibility != "" and _check(GateLexer._T.ANNOTATION):
			annotations.append_array(_parse_annotations())   # `priv @export var x`
		else: break

	if not (_check_kw("func") or _check_kw("operator")):
		_reject_method_modifiers(is_final, is_virtual, is_override)

	if _check_kw("class") or _check_kw("struct") or _check_kw("interface") \
		or _check_kw("trait") or _check_kw("namespace"):
		var cd: GateAST._ClassDecl = _parse_class_like()
		if cd != null:
			cd.annotations = annotations
			cd.is_abstract = is_abstract
			_take_global(cd)
		return cd

	if _cur().type == GateLexer._T.KEYWORD and _looks_like_func_type_decl():
		var vd3: GateAST._VarDecl = _parse_typed_decl()
		if vd3 != null:
			vd3.annotations = annotations
			vd3.visibility = visibility
			vd3.is_static = is_static
			_share_modifiers(vd3)
		return vd3

	if _check_kw("func") or _check_kw("operator"):
		var fd: GateAST._FuncDecl = _parse_func()
		if fd != null:
			fd.annotations = annotations
			fd.visibility = visibility
			fd.is_static = is_static
			fd.is_abstract = is_abstract
			fd.is_virtual = is_virtual
			fd.is_override = is_override
			fd.is_final = is_final
		return fd

	if _check_kw("signal"):
		var sd: GateAST._SignalDecl = _parse_signal()
		if sd != null:
			(sd as GateAST._SignalDecl).annotations = annotations
		return sd

	if _check_kw("enum"):
		var ed: GateAST._EnumDecl = _parse_enum()
		if ed != null:
			(ed as GateAST._EnumDecl).annotations = annotations
		return ed

	if _check_kw("pass"):
		var ss: GateAST._SimpleStmt = GateAST._SimpleStmt.new()
		var pt: GateLexer._Token = _advance()
		ss.at(pt.line, pt.col)
		ss.keyword = "pass"
		return ss

	if _check_kw("var") or _check_kw("const"):
		_leftover = -1
		var vd: GateAST._VarDecl = _parse_var_decl(true)
		if vd != null:
			vd.annotations = annotations
			vd.visibility = visibility
			vd.is_static = is_static
			return vd
		if _leftover >= 0 and _starts_a_second_statement(_leftover):
			var lt: GateLexer._Token = _toks[_leftover]
			_stmt_end_error(lt)
			_leftover = -1
			_skip_to_statement_end()
			return null
		_skip_to_statement_end()
		var vraw: GateAST._RawStmt = _raw_from(start_line, maxi(_cur().line, start_line))
		return vraw

	if _cur().type == GateLexer._T.IDENT and _at_type_alias():
		_saw_alias = true
		return _parse_type_alias()

	if _looks_like_typed_decl() or (_cur().type == GateLexer._T.OP and _looks_like_paren_type_decl()):
		var vd2: GateAST._VarDecl = _parse_typed_decl()
		if vd2 != null:
			vd2.annotations = annotations
			vd2.visibility = visibility
			vd2.is_static = is_static
			_share_modifiers(vd2)
		return vd2

	if _check_op("<") or _check_op("<<") or (_check(GateLexer._T.IDENT)
			and (_peek(1).is_op("<") or _peek(1).is_op("<<"))):
		_err("this declaration's type does not parse",
			"check the brackets: `<a | b>`, `<a, b>`, `Box<T>`, and `>>` closes two")
		_skip_to_statement_end()
		return null

	for a in annotations:
		if (a as GateAST._Annotation).name == "global":
			diagnostics.error("'@global' only applies to a class declaration", a.line, a.col,
				"remove it, or move it onto a `class` at file scope")
			_skip_to_statement_end()
			return null
	if _cur().type == GateLexer._T.KEYWORD and GateLexer.is_gate_only_keyword(_cur().value):
		var kt: GateLexer._Token = _cur()
		diagnostics.error("'%s' is one of GATE's own keywords and declares nothing here"
			% kt.value, kt.line, kt.col,
			"`implements`, `with` and `requires` belong in a class header after its name")
		_skip_to_statement_end()
		return null
	if _refuse_unknown_member():
		return null
	_skip_to_statement_end()
	var raw: GateAST._RawStmt = _raw_from(start_line, maxi(_cur().line, start_line))
	return raw


func _reject_method_modifiers(is_final: bool, is_virtual: bool, is_override: bool) -> void:
	var on_class: bool = _check_kw("class") or _check_kw("struct") or _check_kw("interface") \
		or _check_kw("trait") or _check_kw("namespace")
	var hint: String = "GDScript cannot stop a class from being extended; mark the methods " \
		+ "that must not change instead" if on_class \
		else "declare it `const` if the value must not change. A subclass that redeclares a " \
			+ "field is an error in GDScript whether or not it says so here"
	for pair in [[is_final, "final"], [is_virtual, "virtual"], [is_override, "override"]]:
		if pair[0]:
			_err("`%s` applies to a method" % pair[1], hint)


func _raw_block() -> GateAST._RawStmt:
	var start_line: int = _toks[_i + 1].line if _i + 1 < _toks.size() else _cur().line
	var end_line: int = start_line
	var depth: int = 0
	while not _at_end():
		if _check(GateLexer._T.INDENT):
			depth += 1
		elif _check(GateLexer._T.DEDENT):
			depth -= 1
			if depth == 0:
				_advance()
				break
		elif not _check(GateLexer._T.NEWLINE):
			end_line = maxi(end_line, _cur().line)
		_advance()
	return _raw_from(start_line, end_line)


func _stray_indent() -> bool:
	var j: int = _i - 1
	while j >= 0 and _toks[j].type in [GateLexer._T.NEWLINE, GateLexer._T.COMMENT]:
		j -= 1
	if j >= 0 and _toks[j].is_op(":"):
		return false
	var reported: bool = false
	for d in diagnostics.items:
		if d.level == GateDiagnostics._Level.ERROR and j >= 0 and d.line == _toks[j].line:
			reported = true   # the line above already failed; this is its body
	if not reported:
		_err("unexpected indentation in a class body",
			"indent a line only inside the block it belongs to; this one is not in a function, "
			+ "a class or a property")
	var depth: int = 0
	while not _at_end():
		if _check(GateLexer._T.INDENT):
			depth += 1
		elif _check(GateLexer._T.DEDENT):
			depth -= 1
			if depth == 0:
				_advance()
				break
		_advance()
	return true


const MEMBER_MODIFIERS := ["pub", "priv", "static", "abstract", "virtual", "override", "final"]
const ABSTRACT_TARGETS := ["class", "struct", "interface", "trait", "namespace", "func", "operator"]


func _abstract_is_modifier() -> bool:
	var j: int = _i + 1
	while j < _toks.size():
		var t: GateLexer._Token = _toks[j]
		if t.type != GateLexer._T.KEYWORD:
			return false
		if t.value in ABSTRACT_TARGETS:
			return true
		if not t.value in MEMBER_MODIFIERS:
			return false
		j += 1
	return false


func _parse_class_like() -> GateAST._ClassDecl:
	var kw: GateLexer._Token = _advance()
	var cd: GateAST._ClassDecl = GateAST._ClassDecl.new()
	cd.form = kw.value
	cd.at(kw.line, kw.col)

	if not _at_name():
		_err("expected a name after '%s'" % kw.value)
		_skip_to_statement_end()
		return null
	cd.name = _advance().value

	if _check_op("<"):
		_advance()
		while not _at_end() and not _check_op(">"):
			if _check(GateLexer._T.IDENT):
				cd.generic_params.append(_advance().value)
			if not _match_op(","):
				break
		_expect_op(">", "to close generic parameters")

	if _match_kw("extends"):
		cd.extends_type = _parse_extends_type()

	while true:
		if _match_kw("implements"):
			while _check(GateLexer._T.IDENT):
				var iname: String = _advance().value
				while _match_op("."):
					if not _check(GateLexer._T.IDENT):
						break
					iname += "." + _advance().value
				cd.implements.append(iname)
				if not _match_op(","): break
		elif _match_kw("with"):
			while _check(GateLexer._T.IDENT):
				cd.traits.append(_advance().value)
				if not _match_op(","): break
		elif _match_kw("requires"):
			while _check(GateLexer._T.IDENT):
				cd.requires.append(_advance().value)
				if not _match_op(","): break
		else:
			break

	var header_errs: int = diagnostics.error_count()
	_expect_op(":", "after the class header")
	cd.members = _parse_class_body_after_colon(diagnostics.error_count() == header_errs)
	return cd


## Godot accepts a class body of exactly one statement on the header line
## (`class A: var z = 1`). A `;` after it closes that body rather than chaining a second
## member into the class, so this reads at most one member and never loops on `;`.
##
## `static ...` or `@annotation ...` right after the colon is not a legal one-line body
## at all: Godot leaves the class empty and moves the declaration out to the nearest
## enclosing multi-line scope, passing through any number of further one-line headers.
## An annotation survives the move; a bare leading `static` is dropped. The move goes
## through `_hoisted_decls`, which only a real block or the file level drains.
func _parse_class_body_after_colon(header_ok: bool = true) -> Array:
	if not header_ok:
		_skip_to_statement_end()
		return _parse_block(true)
	if _check(GateLexer._T.COMMENT):
		_advance()
	if _check(GateLexer._T.NEWLINE) or _at_end():
		return _parse_block(true)
	var hoist_static: bool = _check_kw("static")
	var hoist: bool = hoist_static or _check(GateLexer._T.ANNOTATION)
	var out: Array = []
	if _block_depth >= MAX_BLOCK_DEPTH:
		if not _depth_reported:
			var bt: GateLexer._Token = _cur()
			diagnostics.error(
				"blocks nest more than %d levels deep" % (MAX_BLOCK_DEPTH - 1), bt.line, bt.col,
				"GATE's parser is written in GDScript and recurses once per level, so it "
				+ "runs out of stack well before Godot's own parser does. Extract the "
				+ "inner blocks into functions.")
			_depth_reported = true
			_panic = true
			diagnostics.seal()
		return out
	var stmt_line: int = _cur().line
	var stmt_col: int = _cur().col
	_block_depth += 1
	_oneline_class_body += 1
	var m: GateAST._Stmt = _parse_member()
	_oneline_class_body -= 1
	_block_depth -= 1
	if m is GateAST._RawStmt:
		# `_parse_member`'s raw-text fallback grabs whole source lines by number, which here
		# would take the class header too. A one-line body only holds a member GATE parsed.
		diagnostics.error("a one-line class body holds one member", stmt_line, stmt_col,
			"give the class a real indented body, or move just this line there, so GATE "
			+ "can read it")
		return out
	if hoist:
		if hoist_static:
			if m is GateAST._VarDecl:
				(m as GateAST._VarDecl).is_static = false
			elif m is GateAST._FuncDecl:
				(m as GateAST._FuncDecl).is_static = false
		if m != null:
			_hoisted_decls.append(m)
		# `int a, b` clones the extra names onto `_extra_decls` in source order, and those
		# clones must move with `m` - same channel, same order - or `b` is collected a scope
		# too early, the very bug this hoist exists to avoid for `m` itself.
		for extra in _extra_decls:
			if hoist_static and extra is GateAST._VarDecl:
				(extra as GateAST._VarDecl).is_static = false
			_hoisted_decls.append(extra)
		_extra_decls = []
		return out
	if m != null:
		out.append(m)
	_drain_extras(out)
	return out



## Whether every line a body could have occupied was blanked by `@if`, in which case the
## body was written and compiled out rather than missing.

## True where the body's own lines were already reported on - compiled out by `@if`, or
## refused by the lexer for their indentation. Either way "no body" is not the real fault.
func _body_absent_for_another_reason(decl_line: int, next_line: int, decl_col: int) -> bool:
	if _body_compiled_out(decl_line, next_line, decl_col):
		return true
	var last: int = maxi(next_line, decl_line + 1)
	for d in diagnostics.items:
		if d.level == 0 and d.line > decl_line and d.line <= last:
			return true
	return false

func _body_compiled_out(decl_line: int, next_line: int, decl_col: int) -> bool:
	if blanked_lines.is_empty():
		return false
	for ln in range(decl_line + 1, maxi(next_line, decl_line + 1)):
		if blanked_lines.has(ln) and int(blanked_lines[ln]) >= decl_col:
			return true
	return false

func _parse_func() -> GateAST._FuncDecl:
	var kw: GateLexer._Token = _advance()  # func | operator
	var fd: GateAST._FuncDecl = GateAST._FuncDecl.new()
	fd.at(kw.line, kw.col)

	if kw.value == "operator":
		fd.is_operator = true
		if _check(GateLexer._T.OP):
			fd.operator_symbol = _advance().value
			fd.name = "__op_" + _op_ident(fd.operator_symbol)
		else:
			_err("expected an operator symbol after 'operator'")
			return null
	else:
		if not (_check(GateLexer._T.IDENT) or _check(GateLexer._T.KEYWORD)):
			if _check_op("("):
				_err("a lambda on its own is never called; assign it to a variable",
					"Godot rejects this too (\"Standalone lambdas cannot be accessed\").")
			else:
				_err("expected a function name")
			_skip_to_statement_end()
			return null
		fd.name = _advance().value

	if _check_op("<") and _closes_generic_args():
		_advance()
		while not _at_end() and not _check_op(">"):
			if _check(GateLexer._T.IDENT):
				fd.generic_params.append(_advance().value)
			if not _match_op(","):
				break
		_expect_op(">", "to close generic parameters")
	if not _expect_op("(", "after the function name"):
		_skip_to_statement_end()
		return null
	fd.params = _parse_params()
	_expect_op(")", "to close the parameter list")

	if _match_op("->"):
		fd.return_type = _parse_type()

	if not _check_op(":"):
		if _at_stmt_end():
			if _indented_block_follows():
				_err("expected ':' after the function signature",
					("a body belongs to the ':': without one GATE reads `%s` as a bodyless "
					+ "(abstract) declaration, and the lines indented below it belong to "
					+ "nothing") % fd.name)
			else:
				_bodyless_func_line = kw.line
			fd.body = []
			return fd
		_err("expected ':' after the function signature, found '%s'" % _cur().value,
			"add a ':' and a body, or leave it bodyless to declare it abstract")
		_skip_to_statement_end()
		return null
	_advance()

	if _check(GateLexer._T.COMMENT):
		_advance()

	if _check(GateLexer._T.NEWLINE):
		var save: int = _i
		_skip_newlines()
		if _check(GateLexer._T.INDENT):
			_i = save
			fd.body = _parse_block(false)
		else:
			_i = save
			_skip_newlines()
			if _body_compiled_out(kw.line, _cur().line, kw.col):
				if fd.return_type != null and fd.return_type.name != "void":
					diagnostics.error("conditional compilation left '%s' with no body, but it "
						% fd.name + "returns %s" % fd.return_type.describe(),
						kw.line, kw.col,
						"Godot refuses a function that can reach its end without returning. "
						+ "Give it an `@else` arm that returns a value, or declare it `-> void`.")
			elif not _body_absent_for_another_reason(kw.line, _cur().line, kw.col):
				diagnostics.error("Expected indented block after function declaration.",
					kw.line, kw.col,
					"the ':' promises a body: indent one below it, or drop the ':' to "
					+ "declare it bodyless")
			fd.body = []
	else:
		fd.body = _parse_inline_body()
	return fd


func _op_ident(sym: String) -> String:
	const MAP := {
		"+": "add", "-": "sub", "*": "mul", "/": "div", "%": "mod",
		"==": "eq", "!=": "ne", "<": "lt", ">": "gt", "<=": "le", ">=": "ge",
		"**": "pow", "&": "band", "|": "bor", "^": "bxor",
		"<<": "shl", ">>": "shr",
	}
	return MAP.get(sym, "op")


func _parse_signal() -> GateAST._SignalDecl:
	var kw: GateLexer._Token = _advance()
	var sd: GateAST._SignalDecl = GateAST._SignalDecl.new()
	sd.at(kw.line, kw.col)
	if _at_name():
		sd.name = _advance().value
	if _match_op("("):
		sd.params = _parse_params()
		_expect_op(")", "to close the signal parameter list")
	return sd


func _parse_enum() -> GateAST._EnumDecl:
	var kw: GateLexer._Token = _advance()
	var ed: GateAST._EnumDecl = GateAST._EnumDecl.new()
	ed.at(kw.line, kw.col)
	if _at_name():
		ed.name = _advance().value
	# The opening brace may sit on the next line.
	var k: int = _i
	while k < _toks.size() and (_toks[k].type == GateLexer._T.NEWLINE or _toks[k].type == GateLexer._T.COMMENT):
		k += 1
	if k < _toks.size() and _toks[k].is_op("{"):
		_i = k
	if _expect_op("{", "to open the enum body"):
		_skip_newlines()
		while not _at_end() and not _check_op("}"):
			_skip_newlines()
			if _at_name():
				ed.key_lines.append(_cur().line)
				ed.keys.append(_advance().value)
				if _match_op("="):
					ed.values.append(_parse_expr())
				else:
					ed.values.append(null)
			_skip_newlines()
			if not _match_op(","):
				break
			_skip_newlines()
		ed.end_line = _cur().line
		_expect_op("}", "to close the enum body")
	return ed


func _parse_var_decl(strict_end := false) -> GateAST._VarDecl:
	var entry: int = _i
	var kw: GateLexer._Token = _advance()  # var | const
	var vd: GateAST._VarDecl = GateAST._VarDecl.new()
	vd.at(kw.line, kw.col)
	vd.is_const = kw.value == "const"

	if _check_op("["):
		return null if not _rewind_to(kw) else null

	if vd.is_const and (_looks_like_typed_decl() or _looks_like_paren_type_decl()):
		vd.type = _parse_type()
		vd.type.strict = true
	elif not vd.is_const and _looks_like_typed_decl():
		var tn: GateLexer._Token = _cur()
		var ty: GateAST._TypeRef = _parse_type()
		var nm: String = _cur().value if _is_name_token(_cur()) else "name"
		diagnostics.error("'var' does not take a type before the name", tn.line, tn.col,
			"write `%s %s = ...`, or GDScript's own `var %s: %s = ...`"
				% [ty.describe(), nm, nm, ty.describe()])
		_skip_to_statement_end()
		return null
	if not (_check(GateLexer._T.IDENT) or _check(GateLexer._T.KEYWORD)):
		_err("expected a variable name after '%s'" % kw.value)
		_skip_to_statement_end()
		return null
	vd.name = _advance().value
	if vd.type != null:
		if not GateFeatures.enabled("type_first"):
			diagnostics.error("a type-first declaration is turned off here", kw.line, kw.col,
				"write `const %s: %s = ...`, or turn on Project Settings > Gate > Features > Type First"
					% [vd.name, vd.type.describe()])
		if _match_op("="):
			vd.value = _parse_expr()
		else:
			_err("a constant needs a value", "write `const %s %s = ...`" % [vd.type.describe(), vd.name])
		return vd

	if _match_op(":="):
		vd.inferred = true
		vd.value = _parse_expr()
	elif _check_op(":") and _peek(1).type in [GateLexer._T.NEWLINE, GateLexer._T.COMMENT]:
		pass
	elif _match_op(":"):
		if _check_op("="):
			vd.inferred = true
		else:
			vd.type = _parse_type()
		if _match_op("="):
			vd.value = _parse_expr()
	elif _match_op("="):
		vd.value = _parse_expr()

	_parse_accessors(vd)
	# An accessor block and a block-bodied lambda both consume past the declaration
	# line, so neither counts as leftover tokens.
	var value_took_a_block: bool = (vd.value is GateAST._Lambda
		and (vd.value as GateAST._Lambda).block_body)
	if (strict_end and vd.setter == "" and vd.inline_accessors == ""
			and not value_took_a_block
			and not _at_stmt_end() and not _check_op(";")):
		_leftover = _i
		_i = entry
		return null
	return vd


func _parse_accessors(vd: GateAST._VarDecl) -> void:
	if _check_op(":"):
		var start: int = _cur().line
		var colon_col: int = _cur().col
		_skip_to_statement_end()
		var save: int = _i
		_skip_newlines()
		if _check(GateLexer._T.INDENT):
			var depth: int = 0
			while not _at_end():
				if _check(GateLexer._T.INDENT): depth += 1
				elif _check(GateLexer._T.DEDENT):
					depth -= 1
					if depth == 0:
						_advance()
						break
				_advance()
			var raw: String = _raw_from(start + 1, _cur().line - 1).text
			while raw.length() > 0 and raw.unicode_at(raw.length() - 1) in [10, 13]:
				raw = raw.substr(0, raw.length() - 1)
			var kept: PackedStringArray = raw.split("\n")
			while kept.size() > 0:
				var last: String = String(kept[kept.size() - 1]).strip_edges()
				if last == "" or last.begins_with("#"):
					kept.remove_at(kept.size() - 1)
					continue
				break
			vd.setter = "\n".join(kept)
			vd.setter_line = start + 1
		else:
			var line_text: String = _raw_from(start, start).text
			if colon_col - 1 < line_text.length():
				var tail: String = line_text.substr(colon_col - 1).strip_edges()
				while tail.length() > 0 and tail.unicode_at(tail.length() - 1) in [10, 13]:
					tail = tail.substr(0, tail.length() - 1)
				if tail != "" and tail != ":":
					vd.inline_accessors = tail
			_i = save


func _parse_typed_decl() -> GateAST._VarDecl:
	var start: GateLexer._Token = _cur()
	var vd: GateAST._VarDecl = GateAST._VarDecl.new()
	vd.at(start.line, start.col)
	vd.type = _parse_type()
	vd.type.strict = true
	if not _at_name():
		_err("expected a variable name after the type")
		_skip_to_statement_end()
		return null
	vd.name = _advance().value
	if not GateFeatures.enabled("type_first"):
		diagnostics.error("a type-first declaration is turned off here", start.line, start.col,
			"write `var %s: %s = ...`, or turn on Project Settings > Gate > Features > Type First"
				% [vd.name, vd.type.describe()])

	var extra_names: Array = []
	while _check_op(",") and _peek(1).type == GateLexer._T.IDENT:
		_advance()
		var nt: GateLexer._Token = _advance()
		extra_names.append(nt.value)
		if not (_check_op(",") or _check_op("=") or _check_op("{") or _check_op(";")
				or _at_stmt_end()):
			_err("expected ',' or '=' after '%s', found '%s'" % [nt.value, _cur().value],
				"`T a, b` gives every name the one type. To give each name its own type, "
				+ "destructure: `var [T a, U b] = value`.")
			_skip_to_statement_end()
			return null

	if _check_op("{"):
		_advance()
		while not _at_end() and not _check_op("}"):
			if not (_check(GateLexer._T.IDENT) or _check(GateLexer._T.KEYWORD)):
				break
			var acc: String = _advance().value
			if acc in ["get", "set"]:
				if not vd.accessor_requirement.has(acc):
					vd.accessor_requirement.append(acc)
			else:
				_err("expected `get` or `set` in a property requirement, found '%s'" % acc)
			if not _match_op(","):
				break
		_expect_op("}", "to close the property requirement")
		_clone_names(vd, extra_names)
		return vd

	if _check_op("=") and not extra_names.is_empty():
		_err("a value after several names is ambiguous: only '%s' would get it" % vd.name,
			"put each name on its own line, or destructure: `var [T a, T b] = [x, y]`.")
		_skip_to_statement_end()
		return null
	if _match_op("="):
		vd.value = _parse_expr()
	_parse_accessors(vd)
	_clone_names(vd, extra_names)
	return vd


func _clone_names(vd: GateAST._VarDecl, names: Array) -> void:
	for n in names:
		var clone: GateAST._VarDecl = GateAST._VarDecl.new()
		clone.at(vd.line, vd.col)
		clone.name = n
		clone.type = vd.type
		clone.is_static = vd.is_static
		clone.visibility = vd.visibility
		clone.accessor_requirement = vd.accessor_requirement.duplicate()
		_extra_decls.append(clone)


func _share_modifiers(vd: GateAST._VarDecl) -> void:
	for x in _extra_decls:
		var clone: GateAST._VarDecl = x
		clone.annotations = vd.annotations.duplicate()
		clone.visibility = vd.visibility
		clone.is_static = vd.is_static

const MAX_BLOCK_DEPTH := 48


func _parse_block(is_class_body: bool) -> Array:
	var out: Array = []
	if _block_depth >= MAX_BLOCK_DEPTH:
		if not _depth_reported:
			var bt: GateLexer._Token = _cur()
			diagnostics.error(
				"blocks nest more than %d levels deep" % (MAX_BLOCK_DEPTH - 1), bt.line, bt.col,
				"GATE's parser is written in GDScript and recurses once per level, so it "
				+ "runs out of stack well before Godot's own parser does. Extract the "
				+ "inner blocks into functions.")
			_depth_reported = true
			_panic = true
			diagnostics.seal()
		return out
	_block_depth += 1
	var r: Array = _parse_block_body(is_class_body)
	_block_depth -= 1
	return r


func _parse_block_body(is_class_body: bool) -> Array:
	var out: Array = []
	_skip_newlines()
	if not _check(GateLexer._T.INDENT):
		return out
	_advance()  # INDENT
	var seen_a_stmt: bool = false
	while not _at_end() and not _check(GateLexer._T.DEDENT):
		var at_entry: int = _i
		_skip_newlines()
		if _check(GateLexer._T.DEDENT) or _at_end():
			break
		# A bare `;` on its own line is an empty statement, but only once the block has a real
		# one before it. First in the block it is refused, matching a real reload().
		if seen_a_stmt and _check_op(";"):
			while _match_op(";"):
				pass
			_skip_newlines()
			continue
		var before: int = diagnostics.error_count()
		var s: GateAST._Stmt = _parse_member() if is_class_body else _parse_statement()
		if s != null:
			out.append(s)
		_drain_extras(out)
		_drain_hoisted(out)
		_expect_stmt_end(before)
		while _match_op(";"):
			if _at_stmt_end():
				break
			if _check_op(";"):
				continue   # a doubled `;;` is an empty statement, not leftover text
			var before2: int = diagnostics.error_count()
			var s2: GateAST._Stmt = _parse_member() if is_class_body else _parse_statement()
			if s2 != null:
				out.append(s2)
			_drain_extras(out)
			_drain_hoisted(out)
			_expect_stmt_end(before2)
		_skip_newlines()
		seen_a_stmt = true
		if _i == at_entry:
			break
	if _check(GateLexer._T.DEDENT):
		_advance()
	return out


const STATEMENT_STARTERS := ["var", "const", "func", "class", "signal", "enum", "static",
	"if", "for", "while", "match", "return", "pass", "break", "continue", "breakpoint",
	"struct", "interface", "trait", "namespace"]


func _starts_a_second_statement(at: int) -> bool:
	var t: GateLexer._Token = _toks[at]
	if t.type == GateLexer._T.KEYWORD:
		return STATEMENT_STARTERS.has(t.value)
	if t.type in [GateLexer._T.STRING, GateLexer._T.FSTRING, GateLexer._T.NUMBER]:
		return true
	if t.type == GateLexer._T.OP:
		return t.value in [")", "]", "}", ","]
	return (t.type == GateLexer._T.IDENT and at + 1 < _toks.size()
		and _toks[at + 1].is_op("("))


var _leftover: int = -1


func _expect_stmt_end(errors_before: int) -> void:
	if _at_stmt_end() or _check_op(";") or _check(GateLexer._T.INDENT):
		return
	if diagnostics.error_count() > errors_before:
		_skip_to_statement_end()   # this statement already said what is wrong
		return
	if _inside_unclosed_bracket():
		_skip_to_statement_end()
		return
	var j: int = _i - 1
	while j >= 0 and _toks[j].type in [GateLexer._T.NEWLINE, GateLexer._T.INDENT,
			GateLexer._T.DEDENT, GateLexer._T.COMMENT]:
		j -= 1
	if j < 0 or _toks[j].line < _cur().line:
		return   # the statement ran to the end of its line; a block took the NEWLINE
	_stmt_end_error(_cur())
	_skip_to_statement_end()


func _drain_extras(into: Array) -> void:
	if _extra_decls.is_empty():
		return
	into.append_array(_extra_decls)
	_extra_decls = []


## Collects declarations a one-line class body pushed out. Call only where a member is
## genuinely settled - a real block or the file level - never in
## `_parse_class_body_after_colon`, or a chain of headers stops the hoist too early.
func _drain_hoisted(into: Array) -> void:
	if _hoisted_decls.is_empty():
		return
	into.append_array(_hoisted_decls)
	_hoisted_decls = []


func _parse_lambda_inline_body(limit_line: int = 0) -> Array:
	var body_col: int = _cur().col if limit_line == 0 and not _at_end() else -1
	var out: Array = []
	_in_inline_lambda += 1
	while true:
		var before: int = _i
		var saved_col: int = _stmt_col
		if limit_line == 0:
			_stmt_col = _cur().col
		var s: GateAST._Stmt = _parse_statement()
		_stmt_col = saved_col
		if s != null:
			out.append(s)
		if _i == before:
			break
		while _match_op(";"):
			if _at_stmt_end():
				break
			if _check_op(";"):
				continue   # a doubled `;;` is an empty statement, not leftover text
			var s2: GateAST._Stmt = _parse_statement()
			if s2 != null:
				out.append(s2)
		if _at_end() or _check(GateLexer._T.NEWLINE) or _check(GateLexer._T.DEDENT):
			break
		while _check(GateLexer._T.COMMENT):
			_advance()
		if _at_end() or _check(GateLexer._T.NEWLINE) or _check(GateLexer._T.DEDENT):
			break
		if limit_line > 0 and _cur().line > limit_line:
			break
		if body_col >= 0 and _cur().col < body_col:
			break
		if (_check_op(")") or _check_op("]") or _check_op("}") or _check_op(",")
				or _check_op(":")):
			break
		if s == null:
			break
	_in_inline_lambda -= 1
	return out


func _parse_inline_body() -> Array:
	var out: Array = []
	var s: GateAST._Stmt = _parse_statement()
	if s != null:
		out.append(s)
	while _match_op(";"):
		if _at_stmt_end():
			break
		if _check_op(";"):
			continue   # a doubled `;;` is an empty statement, not leftover text
		var s2: GateAST._Stmt = _parse_statement()
		if s2 != null:
			out.append(s2)
	return out

const DECLARATION_KEYWORDS := ["var", "const", "func", "class", "static",
		"signal", "enum", "class_name"]


func _starts_declaration() -> bool:
	for kw in DECLARATION_KEYWORDS:
		if _check_kw(kw):
			return true
	return _looks_like_typed_decl()


func _parse_statement() -> GateAST._Stmt:
	_skip_newlines()
	if _at_end() or _check(GateLexer._T.DEDENT):
		return null

	var start_line: int = _cur().line

	if _check(GateLexer._T.COMMENT):
		var c: GateAST._CommentStmt = GateAST._CommentStmt.new()
		var ct: GateLexer._Token = _advance()
		c.text = ct.value
		c.at(ct.line, ct.col)
		return c

	if _check(GateLexer._T.ANNOTATION):
		var probe: int = _i
		var anns: Array = _parse_annotations()
		_skip_newlines()
		if not anns.is_empty() and (_check(GateLexer._T.DEDENT) or _at_end()):
			if _reject_dangling_annotations(anns):
				return null
			var lone_stmt: GateAST._AnnotatedStmt = GateAST._AnnotatedStmt.new()
			lone_stmt.at(start_line, 0)
			lone_stmt.annotations = anns
			return lone_stmt
		if _reject_statement_annotations(anns):
			return null
		if _starts_declaration():
			_i = probe
			return _parse_member()
		if _annotation_target_dropped(anns):
			anns = []
		var inner: GateAST._Stmt = _parse_statement()
		if inner == null:
			return null
		var wrapped: GateAST._AnnotatedStmt = GateAST._AnnotatedStmt.new()
		wrapped.at(inner.line, inner.col)
		wrapped.annotations = anns
		wrapped.stmt = inner
		return wrapped

	if _check_kw("if"): return _parse_if()
	if _check_kw("for"): return _parse_for()
	if _check_kw("while"): return _parse_while()
	if _check_kw("match") and _match_starts_a_statement(): return _parse_match()
	if _check_kw("return"):
		var kw: GateLexer._Token = _advance()
		var r: GateAST._ReturnStmt = GateAST._ReturnStmt.new()
		r.at(kw.line, kw.col)
		if not _at_stmt_end() and _cur().line == kw.line:
			r.value = _parse_expr()
		return r
	if _check_kw("pass") or _check_kw("break") or _check_kw("continue") or _check_kw("breakpoint"):
		var k: GateLexer._Token = _advance()
		var ss: GateAST._SimpleStmt = GateAST._SimpleStmt.new()
		ss.keyword = k.value
		ss.at(k.line, k.col)
		return ss
	if _check_kw("var") or _check_kw("const"):
		if _peek(1).is_op("["):
			return _parse_destructure()
		var vd: GateAST._VarDecl = _parse_var_decl()
		if vd == null:
			var raw: GateAST._RawStmt = _raw_from(start_line, _cur().line)
			_skip_to_statement_end()
			return raw
		return vd
	if _cur().type == GateLexer._T.KEYWORD and _looks_like_func_type_decl():
		return _parse_typed_decl()
	if _check_kw("func"):
		return _parse_func()
	if (_check_kw("class") or _check_kw("struct")) and _is_name_token(_peek(1)):
		return _parse_class_like()
	if _cur().type == GateLexer._T.IDENT and _at_type_alias():
		_saw_alias = true
		return _parse_type_alias()
	if _looks_like_typed_decl() or (_cur().type == GateLexer._T.OP and _looks_like_paren_type_decl()):
		return _parse_typed_decl()

	return _parse_expression_statement(start_line)


## Where a line's first token starts: an inline `if` after `else:` belongs there.
func _line_start_col(idx: int) -> int:
	var j: int = idx
	while j > 0:
		var prev: GateLexer._Token = _toks[j - 1]
		if prev.line != _toks[idx].line:
			break
		if prev.type in [GateLexer._T.NEWLINE, GateLexer._T.INDENT, GateLexer._T.DEDENT]:
			break
		j -= 1
	return _toks[j].col


func _parse_if() -> GateAST._IfStmt:
	var anchor_col: int = _line_start_col(_i)
	var kw: GateLexer._Token = _advance()
	var st: GateAST._IfStmt = GateAST._IfStmt.new()
	st.at(kw.line, kw.col)
	st.cond = _parse_expr()
	_expect_op(":", "after the condition")
	st.then_body = _parse_body_after_colon(kw)
	while true:
		_skip_newlines()
		# An `elif`/`else` belongs to the `if` at its own column. Inside brackets there
		# is no DEDENT to enforce that.
		if _cur().line != kw.line and _cur().col != anchor_col:
			break
		if _check_kw("elif"):
			var elif_line: int = _cur().line
			_advance()
			var c: GateAST._Expr = _parse_expr()
			_expect_op(":", "after the condition")
			st.elifs.append([c, _parse_body_after_colon(kw), elif_line])
		elif _check_kw("else"):
			st.else_line = _cur().line
			_advance()
			_expect_op(":", "after 'else'")
			st.else_body = _parse_body_after_colon(kw)
			break
		else:
			break
	return st


func _parse_body_after_colon(owner: GateLexer._Token = null) -> Array:
	if _check(GateLexer._T.COMMENT):
		_advance()
	if _check(GateLexer._T.NEWLINE):
		return _parse_block(false)
	if owner != null and not _at_end() and _cur().line > owner.line:
		return _parse_bracketed_block(owner.col)
	return _parse_inline_body()


func _parse_bracketed_block(owner_col: int) -> Array:
	var out: Array = []
	while not _at_end():
		if _check(GateLexer._T.NEWLINE) or _check(GateLexer._T.DEDENT):
			break
		if _check_op(")") or _check_op("]") or _check_op("}") or _check_op(","):
			break
		if _cur().col <= owner_col:
			break
		var before: int = _i
		var saved_col: int = _stmt_col
		_stmt_col = _cur().col
		var st: GateAST._Stmt = _parse_statement()
		_stmt_col = saved_col
		if st != null:
			out.append(st)
		while _match_op(";"):
			if _at_stmt_end():
				break
			if _check_op(";"):
				continue   # a doubled `;;` is an empty statement, not leftover text
			var st2: GateAST._Stmt = _parse_statement()
			if st2 != null:
				out.append(st2)
		if _i == before:
			break
	return out


func _parse_for() -> GateAST._ForStmt:
	var kw: GateLexer._Token = _advance()
	var st: GateAST._ForStmt = GateAST._ForStmt.new()
	st.at(kw.line, kw.col)
	if _at_name():
		st.var_names.append(_advance().value)
	if _match_op(","):
		if _at_name():
			st.var_names.append(_advance().value)
	if _match_op(":"):
		st.var_type = _parse_type()
	if not _match_kw("in"):
		_err("expected 'in' in a for loop")
	st.iterable = _parse_expr()
	if st.iterable is GateAST._Call:
		var c: GateAST._Call = st.iterable
		if c.callee is GateAST._Ident and (c.callee as GateAST._Ident).name == "enumerate":
			st.is_enumerate = true
	_expect_op(":", "after the for header")
	st.body = _parse_body_after_colon(kw)
	return st


func _parse_while() -> GateAST._WhileStmt:
	var kw: GateLexer._Token = _advance()
	var st: GateAST._WhileStmt = GateAST._WhileStmt.new()
	st.at(kw.line, kw.col)
	st.cond = _parse_expr()
	_expect_op(":", "after the condition")
	st.body = _parse_body_after_colon(kw)
	return st


func _match_starts_a_statement() -> bool:
	var nxt: GateLexer._Token = _peek(1)
	if nxt.type == GateLexer._T.OP:
		return not (nxt.value in [".", "?.", "?[", "=", ":=", ",", ")", "]", "}",
			"+=", "-=", "*=", "/=", "%=", "**=", "&=", "|=", "^=", "<<=", ">>="])
	return true


func _parse_match() -> GateAST._MatchStmt:
	var kw: GateLexer._Token = _advance()
	var st: GateAST._MatchStmt = GateAST._MatchStmt.new()
	st.at(kw.line, kw.col)
	st.subject = _parse_expr()
	_expect_op(":", "after the match subject")
	_skip_newlines()
	var bracketed: bool = false
	if _check(GateLexer._T.INDENT):
		_advance()
	elif not _at_end() and _cur().line > kw.line and _cur().col > kw.col:
		bracketed = true
	else:
		return st
	while not _at_end() and not _check(GateLexer._T.DEDENT):
		_skip_newlines()
		if _check(GateLexer._T.DEDENT) or _at_end():
			break
		if bracketed:
			if _check_op(")") or _check_op("]") or _check_op("}") or _check_op(","):
				break
			if _check(GateLexer._T.NEWLINE) or _cur().col <= kw.col:
				break
		var arm_kw: GateLexer._Token = _cur()
		var patterns: Array = []
		var type_tests: Array = []
		patterns.append(_scan_arm_pattern(type_tests))
		while _match_op(","):
			patterns.append(_scan_arm_pattern(type_tests))
		if not type_tests.is_empty() and patterns.size() > 1:
			var tt: GateAST._IsExpr = type_tests[0]
			diagnostics.error(
				"a type pattern binds a name, and GDScript does not allow bindings in an arm with several patterns",
				tt.line, tt.col,
				"give each type its own arm, or bind with `var %s when ...` and test the type in the guard"
					% (tt.operand as GateAST._Ident).name)
		var guard: GateAST._Expr = null
		if _match_kw("when"):
			guard = _parse_expr()
		if not type_tests.is_empty():
			if guard == null:
				guard = type_tests[0]
			else:
				var both: GateAST._Binary = GateAST._Binary.new()
				both.at(guard.line, guard.col)
				both.op = "and"
				both.left = type_tests[0]
				both.right = guard
				guard = both
		_expect_op(":", "after the match pattern")
		var body: Array = _parse_body_after_colon(arm_kw)
		st.branches.append([patterns, guard, body])
		_skip_newlines()
	if not bracketed and _check(GateLexer._T.DEDENT):
		_advance()
	return st


## `Circle c` becomes `var c`, and `c is Circle` goes into the arm's guard.
func _scan_arm_pattern(type_tests: Array) -> GateAST._Expr:
	if not _type_pattern_ahead():
		return _scan_pattern()
	var start: GateLexer._Token = _cur()
	var saw_nullable: bool = _saw_nullable
	var tr: GateAST._TypeRef = _parse_type()
	_saw_nullable = saw_nullable
	if not tr.generic_args.is_empty():
		_generic_uses.append(tr)
	var name_tok: GateLexer._Token = _advance()
	if tr.nullable:
		diagnostics.error("a type pattern never matches null, so it cannot be nullable",
			start.line, start.col,
			"write `%s %s:`, and give null its own arm if it needs one"
				% [tr.describe().trim_suffix("?"), name_tok.value])
		tr.nullable = false
	var pat: GateAST._TypePattern = GateAST._TypePattern.new()
	pat.at(start.line, start.col)
	pat.text = "var " + name_tok.value
	pat.bind_name = name_tok.value
	pat.type = tr
	var id: GateAST._Ident = GateAST._Ident.new()
	id.at(name_tok.line, name_tok.col)
	id.name = name_tok.value
	var test: GateAST._IsExpr = GateAST._IsExpr.new()
	test.at(start.line, start.col)
	test.operand = id
	test.type = tr
	type_tests.append(test)
	return pat


## A type, a name, then `:`, `,` or `when`. GDScript never puts a name right after
## another in a pattern, so this cannot take one Godot accepts. A bare `Node2D:`
## is left alone.
func _type_pattern_ahead() -> bool:
	var n: int = _toks.size()
	var j: int = _pattern_type_end(_i)
	if j < 0:
		return false
	if j + 1 >= n:
		return false
	var name_tok: GateLexer._Token = _toks[j]
	if not _is_name_token(name_tok) or name_tok.is_kw("when"):
		return false
	var after: GateLexer._Token = _toks[j + 1]
	return after.is_op(":") or after.is_op(",") or after.is_kw("when")


func _pattern_type_end(from: int) -> int:
	var n: int = _toks.size()
	if from >= n:
		return -1
	var t: GateLexer._Token = _toks[from]
	var j: int = from + 1
	if t.is_op("{"):
		var db: int = 0
		j = from
		while j < n:
			var bt: GateLexer._Token = _toks[j]
			if bt.type == GateLexer._T.OP:
				if bt.value == "{":
					db += 1
				elif bt.value == "}":
					db -= 1
					if db == 0:
						j += 1
						break
				elif bt.value != "," and not TYPE_ARG_OPS.has(bt.value):
					return -1
			elif bt.type != GateLexer._T.IDENT and bt.type != GateLexer._T.KEYWORD:
				return -1
			j += 1
		if db != 0:
			return -1
	elif t.is_op("<") or t.is_op("<<"):
		var close: int = _generic_span_end(from, false)
		if close < 0:
			return -1
		j = close + 1
	elif t.is_kw("func") and from + 1 < n and _toks[from + 1].is_op("("):
		var dp: int = 0
		j = from + 1
		while j < n:
			var pt: GateLexer._Token = _toks[j]
			if pt.type == GateLexer._T.NEWLINE or pt.type == GateLexer._T.EOF:
				return -1
			if pt.is_op("("):
				dp += 1
			elif pt.is_op(")"):
				dp -= 1
				if dp == 0:
					j += 1
					break
			j += 1
		if dp != 0:
			return -1
		if j < n and _toks[j].is_op("->"):
			return _pattern_type_end(j + 1)
		return j
	elif t.type != GateLexer._T.IDENT:
		return -1
	while j + 1 < n and _toks[j].is_op(".") and _toks[j + 1].type == GateLexer._T.IDENT:
		j += 2
	if j < n and (_toks[j].is_op("<") or _toks[j].is_op("<<")):
		var gclose: int = _generic_span_end(j, false)
		if gclose < 0:
			return -1
		j = gclose + 1
	while j < n and (_toks[j].is_op("[") or _toks[j].is_op("?[")):
		var d2: int = 0
		while j < n:
			var b: GateLexer._Token = _toks[j]
			if b.type == GateLexer._T.OP:
				if b.value == "[" or b.value == "?[":
					d2 += 1
				elif b.value == "]":
					d2 -= 1
					if d2 == 0:
						j += 1
						break
				elif not TYPE_ARG_OPS.has(b.value):
					return -1
			elif b.type != GateLexer._T.IDENT and b.type != GateLexer._T.KEYWORD:
				return -1
			j += 1
		if d2 != 0:
			return -1
	if j < n and _toks[j].is_op("?"):
		j += 1
	return j


func _scan_pattern() -> GateAST._Expr:
	var start: GateLexer._Token = _cur()
	var depth: int = 0
	var prev: GateLexer._Token = null
	while not _at_end():
		var t: GateLexer._Token = _cur()
		var before: GateLexer._Token = prev
		if depth > 0 and prev != null and t.type == GateLexer._T.IDENT \
			and (prev.type == GateLexer._T.IDENT or prev.is_op(">") or prev.is_op("]")
				or prev.is_op("?")):
			diagnostics.error(
				"a type pattern must be a whole arm pattern, not part of an array or dictionary pattern",
				t.line, t.col,
				"bind it with `var %s` there and test the type in a `when` guard: `... when %s is ...`"
					% [t.value, t.value])
		prev = t
		if t.type == GateLexer._T.OP:
			if t.value in ["(", "[", "{", "?["]:
				depth += 1
			elif t.value in [")", "]", "}"]:
				depth -= 1
			elif depth == 0 and (t.value == ":" or t.value == ","):
				break
		elif depth == 0 and t.is_kw("when") and before != null and not before.is_op(".") \
			and not before.is_kw("var"):
			break
		elif t.type == GateLexer._T.NEWLINE and depth <= 0:
			break
		_advance()
	var r: GateAST._RawExpr = GateAST._RawExpr.new()
	r.at(start.line, start.col)
	r.text = _span_text(start, _cur())
	return r


func _parse_destructure() -> GateAST._Stmt:
	var kw: GateLexer._Token = _advance()  # var/const
	var st: GateAST._MultiAssign = GateAST._MultiAssign.new()
	st.at(kw.line, kw.col)
	st.declares = true
	st.destructure = true
	_expect_op("[", "to open the destructuring pattern")
	while not _at_end() and not _check_op("]"):
		if not _parse_pattern_name(st):
			_skip_to_statement_end()
			return null
		if not _match_op(","):
			break
	_expect_op("]", "to close the destructuring pattern")
	_expect_op("=", "in a destructuring assignment")
	st.values.append(_parse_expr())
	return st


func _parse_pattern_name(st: GateAST._MultiAssign) -> bool:
	var tt: GateAST._TypeRef = null
	if _check(GateLexer._T.IDENT) and (_peek(1).is_op(",") or _peek(1).is_op("]")
			or _peek(1).is_op(":")):
		var t: GateLexer._Token = _advance()
		if _match_op(":"):
			tt = _parse_type()
		_add_pattern_name(st, t, tt)
		return true
	if not (_check(GateLexer._T.IDENT) or _check_op("<") or _check_op("{") or _check_op("(")):
		_err("expected a name in the destructuring pattern, found '%s'" % _cur().value,
			"write `name`, `name: Type` or `Type name`, separated by commas.")
		return false
	var tstart: GateLexer._Token = _cur()
	tt = _parse_type()
	if tt == null or not _at_name():
		_err("expected a name after the type in the destructuring pattern, found '%s'"
			% _cur().value, "write `Type name` or `name: Type`.")
		return false
	if not GateFeatures.enabled("type_first"):
		diagnostics.error("a type-first declaration is turned off here", tstart.line, tstart.col,
			"write `%s: %s` in the pattern, or turn on Project Settings > Gate > Features > Type First"
				% [_cur().value, tt.describe()])
	_add_pattern_name(st, _advance(), tt)
	return true


func _add_pattern_name(st: GateAST._MultiAssign, t: GateLexer._Token, tt: GateAST._TypeRef) -> void:
	var id: GateAST._Ident = GateAST._Ident.new()
	id.name = t.value
	id.at(t.line, t.col)
	st.targets.append(id)
	if tt != null:
		tt.strict = true
	st.target_types.append(tt)


func _comma_starts_multi_assign() -> bool:
	var depth: int = 0
	var i: int = _i
	while i < _toks.size():
		var t: GateLexer._Token = _toks[i]
		if t.type == GateLexer._T.NEWLINE or t.type == GateLexer._T.EOF or t.type == GateLexer._T.DEDENT:
			return false
		if t.type == GateLexer._T.OP:
			if t.value in ["(", "[", "{"]:
				depth += 1
			elif t.value in [")", "]", "}"]:
				if depth == 0:
					return false
				depth -= 1
			elif depth == 0 and t.value == "=":
				return true
			elif depth == 0 and (t.value == ";" or t.value == ":"):
				return false
		i += 1
	return false


func _comma_is_enclosed() -> bool:
	var depth: int = 0
	var i: int = _i
	while i < _toks.size():
		var t: GateLexer._Token = _toks[i]
		if t.type == GateLexer._T.NEWLINE or t.type == GateLexer._T.EOF or t.type == GateLexer._T.DEDENT:
			return false
		if t.type == GateLexer._T.OP:
			if t.value in ["(", "[", "{"]:
				depth += 1
			elif t.value in [")", "]", "}"]:
				if depth == 0:
					return true
				depth -= 1
		i += 1
	return false


func _parse_expression_statement(start_line: int) -> GateAST._Stmt:
	if _check_kw("assert") and not _peek(1).is_op("("):
		# Godot 3's bare `assert <expr>`, no parentheses: GATE does not model it,
		# so the whole line passes through raw, the way `setget` already does.
		var raw0: GateAST._RawStmt = _raw_from(start_line, _cur().line)
		_skip_to_statement_end()
		return raw0

	var first: GateAST._Expr = _parse_expr()
	if first == null:
		var raw: GateAST._RawStmt = _raw_from(start_line, _cur().line)
		_skip_to_statement_end()
		return raw

	if _check_op(","):
		if _comma_starts_multi_assign():
			var targets: Array = [first]
			while _match_op(","):
				targets.append(_parse_expr())
			if _match_op("="):
				var st: GateAST._MultiAssign = GateAST._MultiAssign.new()
				st.at(start_line, first.col)
				st.targets = targets
				st.values.append(_parse_expr())
				while _match_op(","):
					st.values.append(_parse_expr())
				return st
		elif not _comma_is_enclosed():
			var raw2: GateAST._RawStmt = _raw_from(start_line, _cur().line)
			_skip_to_statement_end()
			return raw2

	const ASSIGN_OPS := ["=", "+=", "-=", "*=", "/=", "%=", "**=", "&=", "|=", "^=", "<<=", ">>="]
	if _check(GateLexer._T.OP) and _cur().value in ASSIGN_OPS:
		var op: String = _advance().value
		var a: GateAST._AssignStmt = GateAST._AssignStmt.new()
		a.at(start_line, first.col)
		a.target = first
		a.op = op
		a.value = _parse_expr()
		return a

	var es: GateAST._ExprStmt = GateAST._ExprStmt.new()
	es.at(start_line, first.col)
	es.expr = first
	return es


var _bodyless_func_line: int = -1
var _oneline_class_body: int = 0

const GODOT_ANNOTATIONS := ["tool", "icon", "static_unload", "abstract", "onready",
	"export", "export_enum", "export_file", "export_dir", "export_global_file",
	"export_global_dir", "export_multiline", "export_placeholder", "export_range",
	"export_exp_easing", "export_color_no_alpha", "export_node_path", "export_flags",
	"export_flags_2d_render", "export_flags_2d_physics", "export_flags_2d_navigation",
	"export_flags_3d_render", "export_flags_3d_physics", "export_flags_3d_navigation",
	"export_flags_avoidance", "export_storage", "export_custom", "export_tool_button",
	"export_group", "export_subgroup", "export_category", "warning_ignore",
	"warning_ignore_start", "warning_ignore_restore", "rpc", "if", "elif", "else", "endif"]

const GATE_ANNOTATIONS := ["global", "soa", "packed", "observable", "required", "export_if"]


func _check_annotation_name(a: GateAST._Annotation) -> void:
	if GODOT_ANNOTATIONS.has(a.name) or GATE_ANNOTATIONS.has(a.name):
		return
	var near: String = _near_miss(a.name, GODOT_ANNOTATIONS + GATE_ANNOTATIONS)
	if near == "":
		diagnostics.warn("GATE does not know the annotation '@%s'" % a.name, a.line, a.col,
			"it is copied into the output as written, and Godot refuses a file with an "
			+ "annotation it does not know either")
		return
	diagnostics.error("no annotation is called '@%s'" % a.name, a.line, a.col,
		"did you mean `@%s`? Godot refuses a file with an annotation it does not know"
		% near)


const STATEMENT_ANNOTATIONS := ["warning_ignore", "warning_ignore_start",
	"warning_ignore_restore"]


func _reject_statement_annotations(annotations: Array) -> bool:
	if _block_depth <= 0:
		return false
	var found: bool = false
	for a in annotations:
		var an: GateAST._Annotation = a as GateAST._Annotation
		if STATEMENT_ANNOTATIONS.has(an.name) or GATE_ANNOTATIONS.has(an.name):
			continue
		diagnostics.error("'@%s' cannot be applied to a local declaration" % an.name,
			an.line, an.col,
			"Godot allows an annotation on a class member, not on a local: move the "
			+ "declaration out to the class body, or drop the annotation")
		found = true
	return found


const STATEMENT_ONLY_KEYWORDS := ["return", "if", "elif", "else", "while", "for", "break",
	"continue", "await", "self", "super", "breakpoint"]

const DECLARATION_WORDS := ["var", "const", "func", "signal", "enum", "class", "static",
	"extends", "class_name", "struct", "interface", "trait", "namespace", "type", "pub",
	"priv", "abstract", "virtual", "override", "final", "operator"]


func _refuse_unknown_member() -> bool:
	if _oneline_class_body > 0:
		return false
	var head: GateLexer._Token = _cur()
	if head.type == GateLexer._T.IDENT:
		if _godot3_passthrough():
			return false
		var near: String = _near_miss(head.value, DECLARATION_WORDS)
		var hint: String = "did you mean `%s`?" % near
		if near == "":
			hint = ("a class body holds declarations: `var`, `const`, `func`, `signal`, "
				+ "`enum`, `class`, or a type-first one like `int x = 1`")
		if _line_has_op(":="):
			hint = ("a type-first declaration takes `=`: write `%s x = ...`. `:=` is "
				+ "GDScript's inferred form and only follows `var`") % head.value
		elif _peek(1).type == GateLexer._T.NUMBER:
			hint = "a name cannot start with a digit"
		diagnostics.error("'%s' starts no declaration" % head.value, head.line, head.col, hint)
		_skip_to_statement_end()
		return true
	if head.type == GateLexer._T.KEYWORD and STATEMENT_ONLY_KEYWORDS.has(head.value):
		var hint2: String = "a class body holds declarations: move this into a function"
		if _bodyless_func_line > 0 and head.line > _bodyless_func_line:
			hint2 = ("the function declared on line %d has no ':', so it has no body "
				+ "and this line is not inside it: add the ':' and indent the body") 				% _bodyless_func_line
		diagnostics.error("'%s' is a statement, not a declaration" % head.value,
			head.line, head.col, hint2)
		_skip_to_statement_end()
		return true
	return false


const GODOT3_WORDS := ["tool", "export", "onready", "setget", "remote", "master",
	"puppet", "sync", "remotesync", "mastersync", "puppetsync", "slave"]


func _godot3_passthrough() -> bool:
	if GODOT3_WORDS.has(_cur().value):
		return true
	if _peek(1).is_kw("func") or _peek(1).is_kw("var"):
		return true
	var j: int = _i
	while j < _toks.size() and _toks[j].line == _cur().line:
		if _toks[j].type == GateLexer._T.IDENT and _toks[j].value == "setget":
			return true
		j += 1
	return false


func _indented_block_follows() -> bool:
	var j: int = _i
	while j < _toks.size() and _toks[j].type in [GateLexer._T.NEWLINE, GateLexer._T.COMMENT]:
		j += 1
	return j < _toks.size() and _toks[j].type == GateLexer._T.INDENT


const OPENER_OF := {")": "(", "]": "[", "}": "{"}


func _stmt_end_error(t: GateLexer._Token) -> void:
	if t.type == GateLexer._T.OP and OPENER_OF.has(t.value):
		diagnostics.error("a closing '%s' with no opening counterpart" % t.value,
			t.line, t.col,
			"remove it, or add the matching '%s' earlier in the line" % OPENER_OF[t.value])
		return
	diagnostics.error("expected the end of the statement, found %s" % GateLexer.describe(t),
		t.line, t.col,
		"GDScript takes one statement per line; separate two with `;` or a line break. "
		+ "A missing operator or comma reads as a second statement here.")


func _near_miss(word: String, candidates: Array) -> String:
	var best: String = ""
	var best_d: int = 3
	for c in candidates:
		var cand: String = String(c)
		if absi(cand.length() - word.length()) >= best_d:
			continue
		var d: int = _edit_distance(word, cand)
		if d < best_d:
			best_d = d
			best = cand
	return best


func _edit_distance(a: String, b: String) -> int:
	var prev: Array[int] = []
	for j in range(b.length() + 1):
		prev.append(j)
	for i in range(1, a.length() + 1):
		var cur: Array[int] = [i]
		for j in range(1, b.length() + 1):
			var cost: int = 0 if a.unicode_at(i - 1) == b.unicode_at(j - 1) else 1
			cur.append(mini(mini(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost))
		prev = cur
	return prev[b.length()]


func _line_has_op(v: String) -> bool:
	var j: int = _i
	while j < _toks.size() and _toks[j].line == _cur().line:
		if _toks[j].type == GateLexer._T.OP and _toks[j].value == v:
			return true
		j += 1
	return false

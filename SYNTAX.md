# GATE syntax reference

GATE 1.1.0, targeting Godot 4.7.

Valid GDScript is valid GATE. Everything below is additional syntax, and a `.gate` file may
use as much or as little of it as you want. Each section shows what the construct compiles
down to.

## Table of Contents
- [Type names](#type-names)
- [Declarations](#declarations)
- [Statements and lines](#statements-and-lines)
- [Comments](#comments)
- [Nullable types](#nullable-types)
- [Unions and tuples](#unions-and-tuples)
- [Typed callables](#typed-callables)
- [Type aliases](#type-aliases)
- [Typed scenes](#typed-scenes)
- [Narrowing and casts](#narrowing-and-casts)
- [Match type patterns](#match-type-patterns)
- [Signals](#signals)
- [Structs](#structs)
- [Interfaces, traits and namespaces](#interfaces-traits-and-namespaces)
- [Global classes](#global-classes)
- [Generics](#generics)
- [Operators and expressions](#operators-and-expressions)
- [Members and methods](#members-and-methods)
- [Annotations](#annotations)
- [Conditional compilation](#conditional-compilation)
- [Complete example](#complete-example)

## Type names

Lowercase shorthands. Canonical names still work, and engine classes keep theirs.

| GATE | GDScript |
|---|---|
| `int` `float` `bool` `str` | `int` `float` `bool` `String` |
| `i32` `i64` `f32` `f64` | `int` `int` `float` `float` |
| `vec2` `vec3` `vec4` | `Vector2` `Vector3` `Vector4` |
| `vec2i` `vec3i` `vec4i` | `Vector2i` `Vector3i` `Vector4i` |
| `rect2` `rect2i` | `Rect2` `Rect2i` |
| `quat` `xform2d` `xform3d` | `Quaternion` `Transform2D` `Transform3D` |
| `color` `aabb` `plane` `basis` `proj` | `Color` `AABB` `Plane` `Basis` `Projection` |
| `nodepath` `rid` `sname` `any` | `NodePath` `RID` `StringName` `Variant` |

These are type names, not values: `vec2.ZERO` and `vec2(1, 2)` are a compile error
("'vec2' is a type name, not a value") unless the project setting
`Project Settings > Gate > Features > Type Names As Values` is on, in which case they mean
the Godot type - `vec2.ZERO` is `Vector2.ZERO`, `vec2(1, 2)` is `Vector2(1, 2)`. `str(...)`
called as a function is always GDScript's own builtin, never affected either way. `x is
vec2` and `x as vec2` are unaffected in both modes, since a type name is exactly what they
expect there.

Whether these are type names at all is itself a project setting:
`Project Settings > Gate > Features > Shorthand Types`, on by default. Turned off, none of
GATE's shorthands are type names anywhere - `str label`, `vec2 v`, `x is vec2`, `vec2[] a`
and `Box<str>` are all a compile error ("'str' is not a type here") naming the setting and
the Godot spelling to write instead. A file that declares its own class, struct, interface,
trait, namespace, enum or const named like a shorthand keeps meaning that declaration either
way (a constant *named* like one, that is: in `const str NAME = "x"` the shorthand is the
type, and the file has taken nothing) - the setting only decides whether the *shorthand* meaning exists, never removes a name
the file gave itself. (`str` is the one exception: it is also GDScript's own global
`str()` function, so `struct str`, `interface str`, `trait str`, `namespace str` and a generic
`class str<T>` are all refused outright, on either setting - unrelated to this flag and
unchanged from before it existed. A plain, non-generic `class str` is not affected by this and
keeps its meaning, like any other declared name.)

The two settings do not act independently: with Shorthand Types off, Type Names As Values
has nothing to map, so a bare shorthand used as a value stays an error and its hint offers
Shorthand Types instead.

A class, enum or constant you declare with one of these names, or a `class_name` anywhere in
the project, means your own type, as it does in GDScript.

Another file's declarations are named directly: `Damage`, not a path or a preload. A struct,
a class or a top-level `enum` may also be named through its file's `class_name`, as in
GDScript - `RcLib.Damage` - and means the same thing either way. Interfaces, traits and
generics take the direct name only.

The project index is flat, so a struct, interface, trait, generic or namespace declared at
the top level of two files is ambiguous on its own, with no third file involved and no
reference to it anywhere: one of the two is a compile error naming both files, and says
which of them every other file gets. Rename one, or move it inside a class or a namespace.
A `class_name` declared by two files is an error on its own, because Godot
registers one of them and the other will not load. A top-level `enum` of the same bare name
in two files is not an error by itself - two files each writing `enum State` is ordinary -
but a bare, unqualified reference to it from a third file is: rename one, or qualify the
reference through a preload const or a `class_name`.

Names beginning with `__g`, and members named `_gate_*`, belong to the generated code: GATE
writes its temporaries and helpers there, and reads them back when it recompiles its own
output. Declaring one of your own is the one way to confuse it.

## Declarations

A type-first declaration puts the type before the name. `var` works exactly as it does in
GDScript.

```gdscript
int hp = 100            # var hp: int = 100
float speed             # var speed: float = 0.0
str label = "player"    # var label: String = "player"
```

Without an initialiser the declaration takes the type's default value. A union is the one
type that may not have one - see [Unions and tuples](#unions-and-tuples). Names of the same
type can share a line, `int a, b`, and the line's annotations and modifiers apply to every
name. A value after several names, `int a, b = 3`, is an error, since only one of them
would get it. Parameters keep GDScript's own form, `name: Type`; the type-first spelling
is for declarations. A value of a known type that Godot would refuse for the declared
type, such as `int hp = "full"`, is a compile error.

**`str` is `String`.** Every name in the table above is a spelling, not a type: `str` is
Godot's `String`, `vec2` is `Vector2`, `f64` is `float`. There is no GATE string type, no
conversion and no wrapper - `str label = "player"` emits `var label: String = "player"`,
and the value is the same `String` every Godot API takes and returns. Write `String` if you
prefer it; both compile to the same line.

**The type-first form replaces nothing.** `var hp: int = 100` keeps its meaning, and an
annotation carries GATE's own types as well, so `var target: Node2D? = null`,
`var scores: int[] = []` and `var id: <int | str> = 7` all work and mean what the
type-first spellings mean. Every feature in this document is reachable without writing a
single type-first declaration.

**Type-first declarations are themselves a project setting**,
`Project Settings > Gate > Features > Type First`, on by default. Turned off, a type-first
declaration is a compile error naming the setting and the GDScript spelling to write
instead, and nothing else changes: every other feature in this document stays reachable,
because GATE's types work in a GDScript annotation too (`var scores: int[] = []`,
`var target: Node2D? = null`, `var id: <int | str> = 7`) and a struct, interface or trait
body takes `var name: Type = value` just as well. The one thing with no replacement is the
shared line, `int a, b`, since GDScript has no multi-name declaration. The flag is
independent of `Shorthand Types`: with type-first off, `var v: vec2 = Vector2.ZERO` still
means `Vector2`.

**`const` takes the type first as well, `var` does not.** `const int MAX = 10` and
`const str NAME = "player"` are type-first declarations like any other, because a constant
has no keyword-free form to fall back on. A variable has one, so `var` keeps GDScript's own
spelling and nothing else: write `int hp = 100`, or `var hp: int = 100`. Mixing them,
`var int hp = 100`, is neither, and is a compile error naming both spellings.

### Collections

```gdscript
vec2i[] tiles           # Array[Vector2i]
int[] scores            # Array[int]
@packed int[] ids       # PackedInt32Array
{str, int} counts       # Dictionary[String, int]
{str, vec2} spawns      # Dictionary[String, Vector2]
```

`T[]` is always an `Array[T]` unless you ask for `@packed`. `x is int[]` is true for either
form.

The bracket you declare with is the bracket you initialise with: `T[]` takes `[]`,
`{K, V}` takes `{}`. `{T}` with a single parameter is reserved: GATE warns and emits an
untyped `Dictionary`.

### Nested collections

GDScript rejects nested typed collections. GATE accepts them by lowering the inner type to
its `Packed*` equivalent.

```gdscript
int[][] grid            # Array[PackedInt32Array]
vec2[][] paths          # Array[PackedVector2Array]
{str, int[]} buckets    # Dictionary[String, PackedInt32Array]
```

Where the inner type has no `Packed*` equivalent, the inner container is untyped and GATE
warns that the inner type is unenforced.

Two levels is the limit. `int[][][]` is a compile error: the lowering has one `Packed*` level
to spend, and there is no way to write an array of arrays of arrays in GDScript. Hold the
inner arrays in a struct or a class, or leave the type off.

### Numeric width

A packed `int` or `float` array, whether from `@packed` or the inner level of a nested
collection, is a `PackedInt32Array` or `PackedFloat32Array`, which store 32-bit values. A
struct that lowers to a `Vector2/3/4` narrows the same way, since a Vector's components are
32-bit too. GDScript's own `int` and `float` are 64-bit, so either is a narrowing, and GATE
warns once per file when one applies.

What a value past the width does depends on the type. A `float` saturates: `struct P: float
x, y` then `P(1e300, 2.0).x` reads back `inf`. An `int` wraps rather than saturating -
`3000000000` reads back as `-1294967296`.

Use `i64` or `f64` to keep the full width. The packed array is then a `PackedInt64Array` or
`PackedFloat64Array`, and a struct using them lowers to a class rather than a Vector.

```gdscript
@packed float[] samples # PackedFloat32Array
@packed f64[] precise   # PackedFloat64Array
f64[][] grid            # Array[PackedFloat64Array]
```

## Statements and lines

GATE adds nothing here. It enforces what GDScript enforces, because a `.gate` file never
reaches Godot's parser and a line GATE quietly threw away was a line nobody reported.

A line holds one statement, and anything left on the line after it is an error:
`out += "x" "y"`, `a() b()` and `total = base bonus` all are. A missing operator or comma
used to split a line in two, and the second half was dropped or became a statement of its
own, in silence. Separate two statements with `;` or a line break. What GATE deliberately
does not model still passes through: Godot 3's `setget` and its parenthesis-free `assert`.
Several file annotations and `class_name` or `extends` on one line are read as one header.

A `class`, `struct`, `interface`, `trait` or `namespace` header can carry its whole body as
the one statement after the colon: `class Inner extends RefCounted: var z = 1`. That one
member is the entire body, as it is in Godot. After the colon, a `;`, a `static` or an
`@annotation` all end a one-line body rather than adding to it, and the declaration that
follows then belongs to the nearest ENCLOSING multi-line scope - a real indented block, or
the file itself - not to the header it sat next to: `class A: var z = 1; var w = 2`
compiles, but `w` is not a field of `A`; and `class A: static var s = 3` / `class A: @export
var e = 4` leave `A` empty and put `s`/`e` there instead. This passes through any number of
nested one-line headers on the way out: `class A: class B: @export var e = 1` puts `e` on
whatever encloses `A`, not on `A` or `B`. An `@annotation` stays on the moved declaration
(`@export` keeps exporting it; a `static` written after the annotation survives too), but a
bare leading `static` does not - Godot drops it, so the moved declaration is a plain
instance member. Give each member its own line, or a real indented block, to avoid the
surprise.

An indented line must belong to a block. One that opens nothing, in a class body, is an error
rather than raw text in the output.

Blocks nest 47 deep. That is GATE's limit and not GDScript's - Godot's own parser takes 48,
and 100 - and it is there because the parser is recursive descent written in GDScript, which
stops at 1024 calls. A file that nests deeper is refused with one error naming the block that
passes the cap. Extract the inner blocks into functions.

A file indents with one character, as in Godot. The first indented line of code decides
whether it is tabs or spaces; blank lines, comment lines, the inside of a string and lines
inside brackets or after a `\` do not count. A later line indented with the other character
is an error in Godot's own words, `Used tab character for indentation instead of space as
used before in the file.`, and a line indented with both is `Mixed use of tabs and spaces
for indentation.` Nothing after the first such line is read.

A `\` outside a string must end its line. Text, a space, a comment or the end of the file
after it is an error, in Godot's own words: `Expected new line after "\".`

Inside a string a `\` escapes what follows it, in a `"""` block as in a `"` string, so
`"""a\"""b"""` is one string and `"""a\\"""` ends at its own closing quotes. A `\` at the
end of a line inside a string swallows the line break, which is why an escape never
carries into the next line.

An indented block under a header GATE does not read - a Godot 3 `remote func`, for instance -
is kept whole, as the source text it was, and comes out exactly as it went in.

## Comments

`#` and `##` mean what they mean in GDScript, and both are carried into the generated
`.gd`. A `##` block above a declaration is the documentation Godot builds its class
reference from, so it has to stay against the declaration with no blank line between:
GATE keeps it there.

```gdscript
## The damage one hit does.
##
## Capped at `Combat.MAX_DAMAGE`.
int power = 3            # a note on the line it belongs to
```

A comment on its own line is put back above whatever follows it, at that block's
indentation. A blank line between the comment and the declaration is kept if you wrote
one, and never added if you did not. A comment written on the end of a line of code is
put back on that line, with the spacing you gave it.

A comment written **inside** an array literal, a dictionary literal, an `enum` body or a
call's argument list is carried too, and the construct takes its one-per-line form so that
each comment has a line of its own:

```gdscript
enum Blend {
	NORMAL,          ## The usual one.
	## Lightens the image.
	ADD,
}

var spawn = [
	Vector2(0, 0),   # the door
	# the far corner
	Vector2(9, 9),
]
```

Only a construct you wrote across several lines takes any, and only comments written
between its own brackets: one on a single line is left as it was, and a nested literal
never takes a comment belonging to the one around it. An `enum` with no comment inside it
is still emitted on one line, so nothing is reformatted for a feature you are not using.

Two cases are dropped, and both are reported here rather than left to be discovered:

- **Inside a lambda body, or grouping parentheses.** A comment inside a lambda passed as
  an argument belongs to statements in that body rather than to the argument list, and one
  inside grouping parentheses has nothing to attach to, because GATE drops the parentheses
  and re-emits the expression. Measured over 3,495 real files: of the 764 comments written
  inside brackets, 626 are carried and the 138 that are not are these.
- **On a line that became more than one line, or none.** `@rpc func f()` written on a
  single line comes out on two, and a trailing comment on it has no single right home,
  so it is dropped rather than guessed at.

A comment is part of the file's content, so editing one recompiles that file. It does
not rebuild the files that use it, because nothing they read has changed.

## Nullable types

`T?` declares a value that may be null. GATE tracks nullness through guards, early exits and
assignments, and rejects an unguarded dereference.

```gdscript
Node2D? target

var name = player?.profile?.name    # null if any link is null
var first = items?[0]               # null if items is null
var hp = saved ?? 100               # 100 if saved is null

if target != null:
	target.queue_free()             # accepted: guarded
```

`?.` and `?[` yield null when the left side is null, and protect exactly one step. `??`
returns its right side when the left side is null.

Because they yield null, their result is itself a value that may be null: where `a` may be
null, `str n = a?.label` is an error, and `a?.label ?? ""` is not. Where `a` is known not to be
null, `a?.label` has whatever nullability `label` has. A base GATE cannot type gives what it
always gave, so plain GDScript picks up no nullability it did not ask for.

`??` gives null only when its right side may. Both arms of a conditional are read under the
narrowing its condition gives, so `(a ?? b).name` and `(a if c else b).name` are checked
rather than waved through.

A `for` loop cannot iterate null, so an iterable that may be null is an error: guard it, or
write `rows ?? []`.

In a `match`, only an unguarded `null` arm makes the arms after it non-null. `null when flag:`
may not match, so it proves nothing about the arms below it.

## Unions and tuples

```gdscript
<int | str> id = 7              # var id: Variant = 7
<int | str>? maybe              # a union that may also be null
<int, str> entry = [7, "hp"]    # var entry: Array = [7, "hp"]
var [code, label] = entry       # code is an int, label a String
```

A union holds one of its members. A value goes into a union if it fits one member, and a
value that widens to exactly one member - `int` to `float`, `String` to `StringName` or
`NodePath` - is converted. A union goes anywhere else - a narrower union, a plain type, a
parameter, a return - only if every member fits.

An operator is allowed only if every member supports it. A member access or method call is
allowed when every member has it and GATE emits it the same way on each, which means a union
of classes, your own or the engine's. A union holding a built-in type, an array, a dictionary
or another union always needs narrowing first, even where every member does have the member:
`<str | sname>` has `.length()` on both and is still refused. A field of a struct that lowers
to a Vector, a `priv` member or an overloaded method needs narrowing as well. Narrow with
`is` or a `match` pattern. Iterating or indexing a union also needs narrowing, unless every
member has the same element type.

A union declared with no initialiser takes the default of its **first** member, so that
member must have one: `<int | str> u` is fine, `<Item | int> u` is an error naming `Item`.
Put a type that has a default first, give the declaration a value, or declare it
`<Item | int>?`.

A tuple is a fixed-length array with a type per slot. Its length and element types are
checked, a read or write at a constant index has that slot's type, and methods that change
its length or its order are compile errors. Destructuring a nullable tuple needs a null
check first, as indexing it does.

A tuple is an `Array`, and an array is a reference: `var t2 = t` names the same tuple, so a
struct stored in one can be changed through either name. A struct is a value everywhere
else; a tuple is the exception, because it is the array you wrote.

A union compiles to a `Variant` variable and a tuple to an `Array`.

## Typed callables

```gdscript
func(int) -> bool keep = func(x): return x > 0     # var keep: Callable
(func(int) -> int)? maybe_op                        # nullable
keep.call(3)                                        # checked: one int
```

Assigned lambdas and methods must match the signature, and `.call(...)` is checked for arity
and argument types.

### Arrow lambdas

A lambda that is one expression can be written with `=>` instead of `func`:

```gdscript
nums.map((x: int) => x + 1)             # func(x: int): return x + 1
nums.filter((x) => x >= 2)              # untyped, as in GDScript
var add = (a: int, b: int = 10) => a + b
var now = () => Time.get_ticks_msec()
```

The parentheses are always required, even for one parameter, because `(x)` on its own is a
group and only the `=>` after the closing bracket tells the two apart. Parameters follow
exactly the rules a `func` lambda's do: a bare name, `name: Type`, a default, or `...rest`.

The expression is the lambda's value, so it compiles to `return`. The exception is a call
that returns nothing, which GDScript refuses to `return`, so it compiles to a bare statement
instead and the callback works as written:

```gdscript
tween.tween_callback(() => queue_free())   # func(): queue_free()
```

GATE reads that from the method's declared return type, or from ClassDB for an engine
method. Where it cannot tell, it emits `return`. The one case it knows it cannot answer is a
method declared by a base class written in GATE, since the base chain records the name but
not the type; if that method returns `void`, write the `func` form.

A body that needs more than one expression is still a `func` lambda. `=>` takes a single
expression and stops at a comma, so an arrow lambda can be an argument among others.

## Type aliases

```gdscript
type Hp = int
type Loot = <Item | Gold>
type Grid = int[][]
```

Nothing is emitted: every use is replaced by the target. An alias is visible in every file of
the project, but a class, enum, constant, variable, parameter or `class_name` of the same name
wins wherever it is visible. A class declared at the top of another file is visible in every
file, so an alias named like one is never used, and GATE warns where the alias is declared.
An alias that collides with a global `class_name`, an autoload or a name its own file
declares is a compile error. Aliases take no type parameters.

## Typed scenes

```gdscript
PackedScene<Enemy> scene = preload("res://enemy.tscn")
Enemy e = scene.instantiate()           # typed, no cast
```

Compiles to `PackedScene`. `T` must be a Node type. A scene's root type is only known once it
is instantiated, so `is`, `as` and `match` patterns cannot test `PackedScene<T>`: test
`PackedScene`, then the instance.

## Narrowing and casts

After `if x is T:`, or an early exit that proves it, `x` has type `T`. Locals, parameters and
typed instance fields narrow. An untyped field, a static variable or an autoload does not,
because a call GATE cannot see into may rebind it; copy it to a local and test that. A write
through one reference clears what GATE knew about every reference that may be the same object.
A call clears what the function it calls may rebind. Assigning a property that has a setter,
reading one that has a getter, and calling a lambda are handled more coarsely: GATE does not
look inside them, so they clear what it knew about every field and every captured reference.

A failed test narrows too: after `if u is int: return`, a `<int | str>` is a `str`.

`x is int[]` is true for an `Array[int]` and for a `PackedInt32Array`.

`x as Foo` is null when the cast fails. In a type-first declaration inside a function,
`Foo f = x as Foo` is a compile error unless `x is Foo` was proved first or you declare
`Foo?`. Everywhere else, including plain GDScript's `(x as Foo).bar()` and field
initialisers, the cast is trusted.

`is`, `as` and type patterns take a single type, not a union or a tuple.

`x is T?` is true for a `T` or for `null`; `x as T?` is `null` for a `null` operand,
and otherwise casts to `T` the same as `x as T`.

## Match type patterns

```gdscript
match shape:
	Circle c:                       # var c when c is Circle
		return PI * c.r * c.r
	Rect r when r.w == r.h:         # var r when r is Rect and r.w == r.h
		return r.w * r.w
	Node2D:                         # GDScript's own pattern, left alone
		return 0.0
```

The binding has the pattern's type inside its arm. A bare type name with no binding is
GDScript's equality pattern. Structs that lower to a vector cannot be told apart at runtime,
so they are not allowed as patterns.

## Signals

There is no new syntax. For a signal declared with types, `signal hit(amount: int)`, GATE
warns when `hit.emit(...)` or `emit_signal("hit", ...)` passes arguments of the wrong type or
count, and when `hit.connect(f)` is given a function of the wrong arity. They are warnings,
not errors, because Godot accepts those calls.

## Structs

`struct` has value semantics. `class` has reference semantics.

```gdscript
struct Damage:
	int amount
	str source
	float crit = 1.0

var a = Damage(7, "hit")
var b = a                # a copy, not an alias
```

A struct of two to four same-typed `int` or `float` fields lowers to `Vector2/3/4` and
copies with no allocation. The price is the Vector's 32-bit components: the fields narrow,
and GATE warns once per file - see [Numeric width](#numeric-width). Anything else - more
fields, mixed types, a method, a constant or a static member - lowers to a generated
class, and GATE inserts a copy wherever the value is bound to a new location: assignment,
`return`, loop variables, and stores into an array or dictionary. A struct parameter copies
on entry, so a function reached through a signal, `map` or `bind` gets its own copy too, and
a lambda copies the structs it captures when it is created. A struct passed to an engine call,
such as `emit` or `bind`, is copied where it is passed. In a file that uses class-lowered
structs, a value whose type GATE cannot see is copied at run time if it turns out to be one.
A copy owns its own arrays, dictionaries and nested structs.

`==` and `!=` compare fields. An `operator ==` of your own replaces that, and `!=` then
negates it unless you define it too. A struct may be given wherever its Vector is expected,
which is how engine APIs take one; a Vector may not be assigned into a struct, since it says
nothing about which struct it is. A struct that lowers to a class cannot be a dictionary
key: a dictionary finds an object key by identity, so an equal copy would miss it. Key by a
field, or use a struct that lowers to a Vector. A struct field cannot have a getter or a
setter; use a method.

A struct is constructed by calling its name, positionally or with `{ field: value }`.
Positionally, the trailing fields may be left out where each has a default, or is an object
field declared `T?`, whose default is null. The keyed form also takes any field of a value
type. `S()` with no arguments at all builds every field from its default, and a field
without one from its type's own default. A default runs once, and may read the fields
before it. An object-typed field with no default must be given, or declared `T?`. Structs
take methods, operator overloads and constants.

A field of a Vector-lowered struct is read through the Vector's own component, so GATE has
to know what a container holds: a declared `S[]`, a parameter, a loop variable, or a literal
that builds one struct is enough. Through an untyped container built later, `arr[0].c` is
left as written and fails at run time.

```gdscript
struct Vec3f:
	float x, y, z

	func length_squared() -> float:
		return x * x + y * y + z * z

	operator +(o: Vec3f) -> Vec3f:
		return Vec3f(x + o.x, y + o.y, z + o.z)
```

### Struct-of-arrays

`@soa` stores one array per field instead of one array of values.

```gdscript
@soa Particle[] swarm       # swarm_x, swarm_y, swarm_vx, swarm_vy
```

`append`, `size`, `is_empty`, `resize`, `clear`, `swarm[i].field` and `for p in swarm` are
rewritten to operate on the parallel arrays. Any other method is a compile error naming the
ones that work. So is assigning a whole element, `swarm[i] = Particle(...)`, since the
element is not one value anywhere in the output: write its fields instead. Inside the loop
`p` is a value, not a reference: writing `p.x`, capturing `p` in a lambda or storing it
beyond the iteration is a compile error, because none of them would reach the arrays. Write
`swarm[i].x` instead.

An `@soa` array cannot be reached through an instance either. `other.swarm` is not one value,
so it is a compile error: give the class a method that answers what the caller needs, or drop
the `@soa`.

## Interfaces, traits and namespaces

```gdscript
interface Damageable:
	func take_damage(amount: int) -> void
	int health { get }

trait Poolable:
	int _pool_id = -1

	func reset() -> void:
		_pool_id = -1

namespace Combat:
	const MAX_DAMAGE := 999

	class Weapon extends Node2D:
		pass

class Enemy extends CharacterBody2D implements Damageable with Poolable:
	int health = 100

	func take_damage(amount: int) -> void:
		health -= amount
```

- **Interfaces** declare methods and property requirements. Conformance is checked at
  compile time, and `x is Damageable` works at runtime for classes GATE compiled.
- **Traits** inline their members into the implementor. A conflict between two traits is a
  compile error.
- **`requires`** in a trait header, `trait Mover requires speed:`, names members every class
  using the trait must provide.
- **Namespaces** lower to inner classes. A namespaced class cannot be attached to a node as
  its script.

## Global classes

```gdscript
@global class Bullet extends Node2D:
	var speed: float = 400.0
```

`@global` on a top-level `class` gives it its own Godot script, beside the file that
declares it: `res://src/pool.gate` with `@global class Bullet` writes
`res://src/pool.Bullet.gd`, carrying `class_name Bullet`. That makes it a real, attachable
script - it appears in the Create Node dialog and can be dropped on a node - which a class
nested inside a `.gate`'s own output cannot be. The name is project-wide, the same as a
file's own `class_name`: another file uses it with no preload, and two declarations of the
same name are an error naming both.

`@global` is refused on a class nested inside another class, a struct, an interface, a
trait, or a class inside a `namespace` (a namespaced class already cannot be attached; that
has not changed). A generic global class, `@global class Pool<T>:`, writes one script per
instantiation: `Pool<int>` used anywhere in the project gives that instantiation its own
`res://src/pool.__Pool_int.gd`, carrying `class_name __Pool_int`. The generated name keeps
the `__`-prefixed form a generic's own instantiation is already mangled to inside a file,
rather than a shorter one made just for this - a self-referential field of the same
instantiation (`Pool<T> next`, say) still resolves to the one name every other reference to
it already uses, project-wide.

A file's own `class_name` cannot be generic: `class_name Pool<T>` is refused, since Godot
allows one `class_name` per file however it is spelled. Write `@global class Pool<T>:`
instead.

A `@global` class's own body - its `extends` clause, a field or parameter type, an
expression - can only name itself, a project-wide name, or something it declares itself.
Naming a plain sibling declared at the same file's own top level - a class, struct,
interface, trait, namespace, enum, const, var, signal or func that is not itself `@global` -
is refused, since that sibling is not there any more once the class is extracted into its
own script. Mark the sibling `@global` too, or move it inside the class.

## Generics

```gdscript
class Pool<T> extends Node:
	T[] _items

	func acquire() -> T?:
		return _items.pop_back() if _items.size() > 0 else null

	func release(item: T) -> void:
		_items.push_back(item)

var bullets = Pool<Bullet>.new()
```

Each instantiation is monomorphised into a concrete class, so `Pool<Bullet>` holds a real
`Array[Bullet]`. A generic is monomorphised once, in the file that declares it, so
`is Pool<Bullet>` holds across files. Type arguments cannot cross a dynamic `load()`.

The body is checked again for each instantiation. A problem only one type argument causes,
such as `x is T` with `T` a union, is reported where that instantiation is written.

### Generic functions

A function takes type parameters the same way, and is monomorphised the same way:

```gdscript
func first<T>(xs: T[]) -> T:
	return xs[0]

static func box<T>(v: T) -> T[]:
	return [v]

print(first<int>(ns))        # __first_int(ns)
print(box<str>("a"))         # __box_String("a")
```

The type arguments are always written out. They are not inferred from the arguments, so
`first(ns)` is a call to a function called `first`, not an instantiation of this one. One
copy is emitted per set of type arguments actually used, and a generic function nothing
calls emits nothing at all.

Another file's generic function is called through its class name or a preloaded const,
`Helper.box<int>(3)`, and is monomorphised in the file that declares it, the same as a
generic class. Only a *function* template may be followed by `(`: `a.b<c>(d)` where `b` is
not one stays the pair of comparisons GDScript reads it as.

## Operators and expressions

```gdscript
var name = player?.profile?.name        # safe navigation
var hp = saved ?? 100                   # null coalescing
var [x, y] = get_pos()                  # destructuring
var msg = f"{player} scored {pts}"      # f-string
a, b = b, a                             # swap
for i, item in enumerate(items):        # index and value
for k, v in scores:                     # dictionary key and value
```

`<`, `<=`, `>` and `>=` chain: `0 < hp < 100` means `0 < hp and hp < 100`, and the shared
operand is read once, so `0 < roll() < 10` rolls once. The chain is only taken where
GDScript could not have meant it: `(0 < hp) < 100` compares a bool with an int, which
Godot refuses. Where GDScript's own reading is legal the chain is left alone - `a < b < c`
on three bools stays `(a < b) < c`, since comparing two bools is something Godot will do.
`==` and `!=` never chain, because `(a == b) == c` is legal GDScript whatever the types:
`a == b == c` still means `(a == b) == c`. Nor does a type that overloads the operator,
because the chain is built from the operator itself and would never reach the overload -
and where GDScript's own reading of that could not work either, GATE refuses the chain
rather than hand Godot output it will not load. `a < b < c` on a struct whose
`operator <` returns `bool` is a compile error naming the chain, since the reading left
is `(a < b) < c`, a bool compared with the struct. Write it as `a < b and b < c`. An
`operator <` that returns the struct itself is left alone and still chains the way
GDScript reads it, calling the overload twice, because there the second comparison has a
meaning.

The chain is an `and`, and binds like one, so it is bracketed where `and` would be and
nowhere else: `not (0 < hp < 100)` keeps its parentheses, `[0 < hp < 100]` needs none.

### Multidimensional arrays

Off by default. Turn on `Project Settings > Gate > Features > Multidim Arrays`
(`gate/features/multidim_arrays`) to use it.

```gdscript
int[,] grid = [[1, 2], [3, 4]]   # exactly int[][]
grid[1, 0] = 9                   # exactly grid[1][0]
```

`int[,]` is another spelling of `int[][]`, and `a[i, j]` another spelling of `a[i][j]`.
The two are the same type and interchange freely, so a value declared one way can be
assigned to the other. Nothing else changes: the output is the array of arrays GATE
already emitted.

More than two dimensions is refused for the same reason `int[][][]` is, since GDScript
nests typed arrays only one level deep. It is off by default because it is a second way to
write something the language already has, and writing `int[,]` with the flag off is an
error naming the setting.

### Pipe operator (experimental)

Off by default. Turn on `Project Settings > Gate > Experiments > Pipe Operator`
(`gate/experiments/pipe_operator`) to use it.

```gdscript
var shown = raw |> roundi() |> clampi(0, 99)   # clampi(roundi(raw), 0, 99)
var label = name |> _strip() |> _title()       # _title(_strip(name))
```

`x |> f()` is `f(x)`, and `x |> f(a, b)` is `f(x, a, b)`: the piped value becomes the first
argument and whatever else you wrote keeps its order. It is left-associative, so a chain
reads left to right.

The right side has to be a call, brackets included, even when it takes nothing else. `|>`
binds looser than every arithmetic and bitwise operator and tighter than a ternary, so
`a + 1 |> f()` is `f(a + 1)` and `a |> f() if c else d` chooses between two pipelines.
Ordinary bitwise or, `a | b`, is untouched.

It is experimental because it has to earn a new operator against the confusion of one, and
unlike the rest of GATE it solves nothing specific to Godot. Writing `|>` with the flag off
is an error naming the setting, not a syntax error.

Where `??`, `?.` or `?[` need part of an expression computed first, anything to its left that
could run code is computed first too, so evaluation order and count match GDScript.

An expression may nest 180 levels, counting one for every operator, call and member: a flat
chain of 180 terms, or 90 steps of `a()[0]`. Parentheses nest 47. Both are GATE's limits, not
GDScript's, and both exist because GATE's passes recurse in GDScript, which stops at 1024
calls. Past either, the file is refused with one error rather than compiled from a tree the
passes could not finish walking. Split the expression into named intermediates.

### Swizzling

```gdscript
vec3 p = Vector3(1, 2, 3)
vec2 flat = p.xz                # Vector2(p.x, p.z)
p.xy = Vector2(5, 6)            # writes p.x and p.y
```

On statically typed vectors only. An untyped `v.xy` is left alone, since it may be a property
of your own.

### Object initialisers

```gdscript
var e = scene.instantiate({ position: spawn, hp: 40 })
var l = Label.new({ text: "Ready" })
var d = Damage({ amount: 3, source: "fire" })
```

The object is constructed, then each key is assigned in order. A class whose `_init` takes a
parameter keeps GDScript's meaning - the dictionary is passed as the argument - and GATE warns
when its keys name the class's properties. A bare key is then a variable, so one that names
nothing in scope is an error. Keys are bare names; `{ "text": ... }` is an ordinary
dictionary.

### Destructuring

`var [a, b] = value` binds each element of an array or a tuple to a name. Any name can
take a type, in either spelling:

```gdscript
var [moves: Move[], marks: Mark[]] = components
var [Move[] moves, Mark[] marks] = components
var [id: int, label] = entry
```

The pattern already sits inside a `var`, so `name: Type` is the spelling to reach for, and
it is the one that always works. `Type name` is a type-first declaration like any other and
follows `Project Settings > Gate > Features > Type First`; with that off, a slot spelled
that way is a compile error naming the setting and the `name: Type` form. Destructuring
itself is never refused by the flag, GDScript having none of its own to fall back on.

A name with a scalar or object type is declared with it, and a name without one takes the
tuple slot's type when there is one. A name typed as an array or a dictionary is the slot's
own object, so `moves.append(m)` changes `components[0]`, typed or not. What is read from
it is typed as a typed array's would be: `for m in moves` declares `m` a `Move`, and so does
`var first := moves[0]`.

Because it is whatever the slot holds, a typed parameter, return, field or variable that
GATE can see refuses it. That is a compile error. The fix is a copy you write:
`Move[] kept = []`, then `kept.assign(moves)`. A copy made from it with `duplicate()`,
`slice()` or `filter()`, or a dictionary's `keys()` and `values()`, is untyped as well.
It is refused the same way, named as the call that made it. The rule holds through
either side of a ternary or `??` too, named as the whole expression. A `for` loop
variable, an `as` cast (trusted by design), and a call through a `Callable` are not
checked. Storing a value of the wrong element type in it is an error too, by `append`,
`insert`, `assign`, `+=`, an index or a whole assignment. So is a store into an array or
dictionary value nested inside it, such as `grid[0].append(x)` on an `int[][]`. That
holds only as far as the nested collections rule above enforces: `grid[0]` on a
`bool[][]` is untyped, the same as a real `bool[][]` variable's own element, so nothing
stored in it is checked either. A nested level that lowers to a `Packed*` array has no
`assign` method at all, which Godot refuses outright. `grid[0].assign([1])` is always an
error naming the real reason, with `append_array` as the fix. `+=` with a plain Array on
that same level is also refused (`grid[0] += [1]`), but `+=` with another packed array of
the same *exact* kind is not: Godot dispatches it by the runtime type of both sides, and
two matching packed arrays add fine (`grid[0] += grid[1]`, both `PackedInt32Array`). "The
same kind" means the same `Packed*` array, not just the same canonical element name:
`i64`/`f64` opt out of the default 32-bit storage width, but not the type itself, so
`PackedInt32Array` and `PackedInt64Array` are still different arrays and
`int[][] += i64[][]` is refused, even though `i64` and `int` share a canonical name. The
right side has to be a nested alias position too, resolved the same deterministic way as
the left. A bare alias name is never treated as packed, whatever it actually holds at
runtime, since only a nested position is forced to Packed by the emitter's own rule.
A store through the untyped alias itself is checked as if it reached a real typed array,
with one known gap: a `StringName` value stored into a `str[]` alias element is not
caught, so it stays a `StringName` where a real `Array[String]` would hold a `String`.
`+=` and a whole reassignment on a bare (non-nested) alias name are different: both
reassign the untyped local rather than mutating the source array in place. A converting
element (a `float` into an `int` slot, say) does not actually convert. The value stays
what it was, which a real typed array could never hold, so both are refused for that,
with a hint to convert explicitly or use `append`/`assign` instead, which do reach the
real array and convert. A type on a name
must hold the tuple slot's value without loss: `float` over an `int` slot is fine, `int`
over a `float` slot is an error, and a name over a nullable slot must be nullable or
`Variant`. The source itself is trusted, as `as` is: if `components[0]` holds something
that is not a `Move`, Godot reports it on the line that reads it. A number of the wrong
kind is converted instead, where the read is typed, as a tuple slot converts it.

`int a, int b = p` is not destructuring and is an error; the brackets are what destructures.

## Members and methods

```gdscript
class Enemy extends CharacterBody2D implements Damageable:
	pub int health = 100
	priv vec2[] _patrol
	const MAX_HP := 100

	@observable int score = 0

	override func _ready() -> void:
		reset()

	virtual func on_hit() -> void

	final func commit() -> void:
		pass
```

| keyword | effect |
|---|---|
| `pub` | public, and the default for a type-first declaration |
| `priv` | private; the emitted name is prefixed with `_` |
| `override` | checked against every class up the chain, and an error if none declares it |
| `virtual` | declared without a body; calling it on a class that does not override it reports an error at run time |
| `final` | cannot be overridden |
| `operator` | operator overload, rewritten where the operand type is known |

`override`, `virtual` and `final` apply to methods. On a variable, constant, signal, enum or
class they are an error: GDScript has no way to override a field, so there they could only be
decoration.

`priv` prefixes the underscore GDScript uses for a private member, so `priv int x` is emitted
as `_x`, and that name has to be free. A `pub int _x` beside it, one in a base class, one
inlined from a trait, or a member of the engine class the script extends, is a compile error:
two members of one name do not load, and `priv func ready()` on a Node would quietly become
Godot's `_ready` and run on tree entry.

Methods may be overloaded by argument count. Two overloads taking the same number of
arguments are a compile error.

## Annotations

| annotation | effect |
|---|---|
| `@observable` | declares a signal `on_<name>_changed(value)` and a getter/setter pair that emits it when the value changes, also when part of a struct it holds changes |
| `@soa` | stores an array of structs as one array per field |
| `@packed` | asks for the `Packed*` lowering where it is not automatic |
| `@required` | on an exported object property of a Node script: asserts in `_ready` that it was set; debug builds only, and not in the editor |
| `@export_if(cond)` | shows the exported property in the inspector only while `cond` holds; the script must be `@tool` |

```gdscript
@tool
extends Node

@export @required Node2D target
@export bool use_timer = false
@export_if(use_timer) float delay = 1.0
```

`@observable` writes the signal itself, so a function, signal or field of your own named
`on_<name>_changed` is a compile error. It is a change notification, not a write
notification: the setter returns without storing or emitting when the new value equals the
old one, so assigning the value a field already holds does nothing.

`@required` merges its check into your own `_ready` if you have one. `@export_if` generates
`_validate_property`, or merges into yours, and makes the condition's properties refresh the
inspector when they change. GATE never adds `@tool` itself.

GDScript's own annotations pass through unchanged. `@export` on a struct that lowers to a
class is a compile error: that class is a `RefCounted`, and Godot exports only Resources and
Nodes. A Vector-lowered struct exports as its Vector.

## Conditional compilation

`@if`, `@elif`, `@else` and `@endif` resolve when the file compiles, each alone on its own
line, any indentation. A block whose condition is false is blanked, not deleted: every line
after it keeps its original line number, so diagnostics, breakpoints and the sourcemap need
no special handling. A dropped block is never parsed, so it can hold code that would not
compile at all.

```gdscript
@if DEBUG
print("debug build")
@elif EDITOR
print("running in the editor")
@else
print("release")
@endif
```

A condition is a symbol, `!`, `&&`, `||`, parentheses, and a comparison against
`GODOT_VERSION`:

```gdscript
@if GODOT_VERSION >= 4.7 && (WINDOWS || ANDROID) && !EDITOR
```

`>`, `<`, `>=`, `<=`, `==` and `!=` are only defined for `GODOT_VERSION`. The right side is a
version literal such as `4`, `4.7` or `4.7.2`; a missing component reads as `0`, so `4.7`
means the literal `4.7.0` - `GODOT_VERSION == 4.7` is false on 4.7.2, `GODOT_VERSION >= 4.7`
is true on it. Pick the operator that says what you mean.

Symbols, read from Godot itself, as of the moment the file compiles - not from a maintained
list of possible values, but the platform and architecture tags below are a fixed list of
names GATE recognises:

| Symbol | Source |
|---|---|
| `DEBUG` | `OS.is_debug_build()`, at compile time |
| `RELEASE` | `not OS.is_debug_build()`, at compile time |
| `EDITOR` | `Engine.is_editor_hint()`, at compile time - true while the file is being compiled by the editor, which is what an F5 run loads, not "true while playing in the editor"; a `@if EDITOR` block is baked into the `.gd` and stays there until the file compiles again |
| `EXPORT` | true only during an export recompile |
| a platform or architecture tag | `OS.has_feature(tag)`, upper-cased with every non-alphanumeric character turned into `_`, for a fixed list of 18 tags: `WINDOWS`, `MACOS`, `LINUX`, `BSD`, `ANDROID`, `IOS`, `WEB`, `UWP`, `PC`, `MOBILE`, `X86_32`, `X86_64`, `ARM32`, `ARM64`, `RV64`, `PPC32`, `PPC64`, `UNIVERSAL`. A real Godot feature tag outside this list (`threads`, `movie`, `d3d12`, `etc2`, a preset's own custom feature not also listed in `gate/compiler/defines`) is an unknown-symbol error, not silently false |
| `GODOT_VERSION` | `Engine.get_version_info()`, usable only in a comparison |

Plus any name declared in the project setting `gate/compiler/defines` (a `PackedStringArray`),
wherever it is read - a plain compile, an F5 run in the editor, a headless build. An entry is
either `NAME` (declared, true) or `NAME=0` / `NAME=false` (declared, false; `NAME=1` and
`NAME=true` also work, reading the same as bare `NAME`). That is how a build without Godot's
own knowledge of something, such as `DEMO_BUILD`, gets turned on and off without touching the
`@if` that names it: list it, or set it to `0`. Whitespace around the `=` is ignored. Taking a
name out of the list entirely is different from setting it to `0`: any `@if` still naming it
becomes an unknown-symbol error, the same as never having listed it, rather than a silent
false - a name Godot cannot see for itself is only ever on or off because the project said so
in this one place, so an unrecognised or malformed entry is a compile error naming the
setting too, not a guess.

An unknown symbol is a compile error naming the setting: a typo does not silently delete
code from the build.

At export, `.gate` files never reach the pack; only the `.gd` they built does. GATE's export
plugin recompiles each `.gd` that has one, with a table built entirely from the export
preset - `EXPORT` true, `DEBUG` from the preset's debug flag, `EDITOR` false, and every
platform and architecture tag decided by whether the preset names it, never by the machine
doing the exporting. A release build genuinely lacks a `@if DEBUG` block rather than merely
not running it, and exporting for one platform from a machine running a different one does
not leak the host's own tags: exporting for Android from a Windows machine does not also set
`WINDOWS`. A preset's own custom feature works the same way, with one extra step: list its
name in `gate/compiler/defines` too. That is the only way the editor can know the name exists
at all, since `OS.has_feature()` on the machine doing the editing has never heard of it and an
undeclared name is an unknown-symbol error long before any export runs. In an exported build
the preset is what decides it, so a name the preset carries is true there whatever value the
setting gave it in the editor. The `.gate` and its built `.gd` on disk are never changed by an
export; only the packed copy differs.

## Complete example

```gdscript
namespace Combat:

	interface Damageable:
		func take_damage(amount: int) -> void

	trait Poolable:
		int _pool_id = -1

		func reset() -> void:
			_pool_id = -1

	struct Damage:
		int amount
		float crit = 1.0

	class Enemy extends CharacterBody2D implements Damageable with Poolable:
		pub int health = 100
		priv vec2[] _patrol
		priv {str, float} _resistances

		@observable int hp_display = 100

		override func _ready() -> void:
			reset()

		func take_damage(amount: int) -> void:
			var mult = _resistances.get("phys") ?? 1.0
			health -= int(amount * mult)
			hp_display = health

		func nearest_point(from: vec2) -> vec2?:
			if _patrol.is_empty():
				return null
			var best = _patrol[0]
			for p in _patrol:
				if from.distance_to(p) < from.distance_to(best):
					best = p
			return best
```

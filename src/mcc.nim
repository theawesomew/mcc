import std/[deques, options, tables, sequtils, strformat, parseutils]

type
  TypeTableRef = distinct int

proc `==`(x, y: TypeTableRef): bool {.borrow.}

const NonRef: TypeTableRef = 0.TypeTableRef

type
  MccNotImplemented = object of CatchableError
  MccCompilerError = object of Defect

type
  Reg = enum zero, at, v0, v1, a0, a1, a2, a3, t0, t1, t2, t3, t4, t5, t6, t7,
    s0, s1, s2, s3, s4, s5, s6, s7, t8, t9, k0, k1, gp, sp, fp, ra

  BasicCType = enum
    btBool = 0
    btChar = 1
    btShort = 2
    btInt = 3
    btLong = 4
    btLongLong = 5
    btFloat = 6
    btDouble = 7
    btLongDouble = 8
    btArray = 9
    btStruct = 10
    btPointer = 11
    btVoid = 12
    btFunc = 13

  CTypeFlag = enum
    cfConstant = 0
    cfUnsigned = 1
    cfVolatile = 2

  CType = ref object of RootObj
    flags: set[CTypeFlag]
    name: ref string
    size: int = -1 # Default size for types, attempting to call `sizeof(T)` for a type with size = -1 is an error by default

  PrimitiveType = ref object of CType
    kind: BasicCType # TODO: this is not completely type safe, we should split the BasicCType later

  # All of the references use `int` which references the index of the type in the table
  PointerType = ref object of CType
    pointee: TypeTableRef

  ArrayType = ref object of CType
    elementKind: TypeTableRef
    length: Option[int] # Consider variable length arrays

  StructType = ref object of CType
    structId: TypeTableRef
    fields: seq[StructField]

  FuncType = ref object of CType
    parameters: seq[TypeTableRef]
    returnType: TypeTableRef

  StructField = object
    typ: TypeTableRef
    name: ref string
    offset: int

  CTypeKey = object
    kind: BasicCType
    flags: set[CTypeFlag]
    length: int = 0
    refer: TypeTableRef = NonRef
    lrefer: seq[TypeTableRef] = @[]

  SFlag = enum
    sfConst = 0
    sfLocal = 1

  SValue = object
    kind: TypeTableRef
    r1: Reg
    r2: Reg = zero
    flags: set[SFlag]
    constant: int32 # the architecture is 32-bit
    offset: int = 0 # if the value is a stack allocated local, then we take offset(r1) which will invariably be by the frame pointer for a while

method toKey(t: CType): CTypeKey {.base.} =
  raise newException(Defect, "toKey call on abstract C type")

method toKey(t: PrimitiveType): CTypeKey =
  result = CTypeKey(kind: t.kind, flags: t.flags)

method toKey(t: PointerType): CTypeKey =
  result = CTypeKey(kind: btPointer, flags: t.flags, refer: t.pointee)

method toKey(t: ArrayType): CTypeKey =
  result = CTypeKey(kind: btArray, flags: t.flags, refer: t.elementKind, length: t.length.get(-1))

method toKey(t: StructType): CTypeKey =
  result = CTypeKey(kind: btStruct, flags: t.flags, lrefer: t.fields.map(proc (f: StructField): TypeTableRef = f.typ))

method toKey(t: FuncType): CTypeKey =
  result = CTypeKey(kind: btFunc, flags: t.flags, refer: t.returnType, lrefer: t.parameters)

var types: seq[CType] = @[]
var internTable: Table[CTypeKey, TypeTableRef] = initTable[CTypeKey, TypeTableRef]()
var vstack: Deque[SValue] = toDeque[SValue]([])

proc getOrAddType(typ: CType): TypeTableRef =
  let key = typ.toKey()
  if not internTable.hasKey(key):
    types.add typ
    internTable[key] = (types.len() - 1).TypeTableRef
  result = internTable[key]

proc parseRet(input: string, pointer: var int): TypeTableRef =
  var ident = input.parseIdent()
  pointer += len(ident)
  case ident:
    of "int":
      let typ: PrimitiveType = PrimitiveType(kind: btInt, flags: {}, name: nil, size: 4)
      return typ.getOrAddType()
    else:
      raise newException(MccNotImplemented, "No other types have been implemented yet!")

# The use of `ident` is horrific naming. What are we even doing with that one bruh?
proc tryCompileStmt (input: string, pointer: var int): Option[string] =
  var ident = input.parseIdent(pointer)
  pointer += len(ident)
  case ident:
    of "return":
      pointer += input.skipWhitespace(pointer)
      var constant: int
      var length: int
      try:
        length = input.parseInt(constant, pointer)
        if length == 0:
          raise newException(MccNotImplemented, "Only `return` statements with constant return values are supported")
      except ValueError:
        raise newException(MccCompilerError, "Integer constant has value that cannot be expressed 32-bit word")

      if constant > high(int32) or constant < low(int32):
        raise newException(MccCompilerError, "Integer constant has value that cannot be expressed 32-bit word")

      pointer += length

      assert input[pointer] == ';'
      inc pointer

      let typ: PrimitiveType = PrimitiveType(kind: btInt, flags: {}, name: nil, size: 4)
      let typeRef = typ.getOrAddType()
      vstack.addFirst(SValue(kind: typeRef, r1: v0, flags: {sfConst}, constant: cast[int32](constant)))

      return some[string](&"  li $v0, {constant}\n")
    else:
      return none[string]()

proc parseIdentifier(input: string, pointer: var int): ref string =
  result = new(string)
  let length = input.parseIdent(result[], pointer)
  if length == 0:
    raise newException(MccCompilerError, "Invalid identifier")
  pointer += length

proc compileFuncBody(input: string, pointer: var int): string =
  assert input[pointer] == '{'
  inc pointer
  pointer += input.skipWhitespace(pointer)
  var compiledStmt = tryCompileStmt(input, pointer)
  while compiledStmt.isSome():
    result.add compiledStmt.get()
    pointer += input.skipWhitespace(pointer)
    compiledStmt = tryCompileStmt(input, pointer)

  pointer += input.skipWhitespace(pointer)
  assert input[pointer] == '}'
  inc pointer

proc compileFunc(input: string, textOutput: var string, pointer: var int): void =
  let retType = parseRet(input, pointer)
  pointer += input.skipWhitespace(pointer)
  let identifier = parseIdentifier(input, pointer)
  pointer += input.skipWhitespace(pointer)

  assert input[pointer] == '('
  inc pointer
  assert input[pointer] == ')'
  inc pointer

  let typ = FuncType(flags: {}, name: identifier, parameters: @[], returnType: retType)
  if not internTable.hasKey(typ.toKey()):
    types.add typ
    internTable[typ.toKey()] = (types.len() - 1).TypeTableRef

  pointer += input.skipWhitespace(pointer)
  let funcBody = compileFuncBody(input, pointer)
  textOutput.add(&"{identifier[]}:\n")
  textOutput.add("  push $ra\n  begin\n")
  textOutput.add(funcBody)
  textOutput.add("  end\n  pop $ra\n  jr $ra\n")

when isMainModule:
  var source = """
int main () {
  return 1;
}
"""

  var textOutput = """
.text
"""

  var dataOutput = """
.data
"""

  var pointer = 0
  pointer += source.skipWhitespace(pointer)
  compileFunc(source, textOutput, pointer)
  discard source.skipWhitespace(pointer)

  echo textOutput
  echo dataOutput

import std/[deques]

type BasicCType = enum 
  BOOL = 0
  CHAR = 1
  SHORT = 2
  INT = 3
  LONG = 4
  LONG_LONG = 5
  FLOAT = 6
  DOUBLE = 7
  LONG_DOUBLE = 8
  STRUCT = 9
  POINTER = 10
  VOID = 11
  FUNC = 12

type CTypeFlags = enum
  BASIC = 0
  UNSIGNED = 1
  ARRAY = 2
  VLA = 3
  ENTRY = 4


type CType = object
  typ: BasicCType 
  flags: set[CTypeFlags]
  reference: int16

    
type SFlags = enum 
  NONE = 0

type SValue = object
  registers: int8 # Two registers the value is stored in (second register for `long long`s). Mipsy only has 32 registers with registers ($0/$zero, $1/$at, $26/$k1, $27/$k2) reserved for system user, meaning 4 bits per register is sufficient.



#let vstack = @[].toDeque
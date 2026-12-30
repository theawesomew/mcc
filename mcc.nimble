# Package

version       = "0.1.0"
author        = "Will Kennedy"
description   = "A C89-compliant(ish) C compiler targetting Mipsy assembly"
license       = "GPL-2.0-or-later"
srcDir        = "src"
bin           = @["mcc"]


# Dependencies

requires "nim >= 2.2.10"

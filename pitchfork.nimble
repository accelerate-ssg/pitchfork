# Package

version       = "0.5.0"
author        = "Jonas Schubert Erlandsson, Hannes Elvemyr, Claude"
description   = "Multi-language template engine: one bytecode VM, per-language frontends"
license       = "MIT"
srcDir        = "src"

# Dependencies

requires "nim >= 1.6.12"

# The Liquid frontend renders against an arena context store, so that every
# context access can be tracked by node identity.
requires "https://github.com/accelerate-ssg/arena.git#v0.1.2"

# Tasks

task clib, "Build C shared library":
  exec "nim c --app:lib -d:release -o:libliquid.dylib src/pitchfork/liquid_c.nim"

requires "regex >= 0.27.0"
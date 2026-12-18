#!/usr/bin/env python3
"""Add source files (relative to lichess-client-legacy/) to the Xcode project: file refs, the main group, the app Sources phase.
usage: add_to_pbxproj.py Foo.m Foo.h ...   (idempotent)"""
import sys, hashlib, re
P = 'lichess-client-legacy.xcodeproj/project.pbxproj'
s = open(P).read()
def uid(seed): return hashlib.md5(seed.encode()).hexdigest()[:24].upper()
anchor_group = '248DB4512FFF9AF400E32D03 /* LCSMoveChecker.m */,\n'       # inside main group
anchor_src = '248DB4522FFF9AF400E32D03 /* LCSMoveChecker.m in Sources */,\n'
for f in sys.argv[1:]:
    if ('path = "lichess-client-legacy/%s"' % f) in s: continue
    ref, bf = uid('ref' + f), uid('bf' + f)
    base = f.split('/')[-1]
    # Stockfish sources are built optimised even in Debug (an -O0 engine is far too slow)
    flags = ' settings = {COMPILER_FLAGS = "-O2 -DNDEBUG -DNO_PREFETCH"; };' if f.startswith('stockfish/') else ''
    kind = {'.m': 'sourcecode.c.objc', '.mm': 'sourcecode.cpp.objcpp', '.h': 'sourcecode.c.h', '.c': 'sourcecode.c.c', '.cpp': 'sourcecode.cpp.cpp'}[f[f.rfind('.'):]]
    s = s.replace('/* Begin PBXFileReference section */\n', '/* Begin PBXFileReference section */\n\t\t%s /* %s */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = %s; name = "%s"; path = "lichess-client-legacy/%s"; sourceTree = SOURCE_ROOT; };\n' % (ref, base, kind, base, f), 1)
    line_g = '\t\t\t\t%s /* %s */,\n' % (ref, base)
    i = s.index(anchor_group); i = s.index('\n', i) + 1
    s = s[:i] + line_g + s[i:]
    if not f.endswith('.h'):
        s = s.replace('/* Begin PBXBuildFile section */\n', '/* Begin PBXBuildFile section */\n\t\t%s /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */;%s };\n' % (bf, base, ref, base, flags), 1)
        i = s.index(anchor_src); i = s.index('\n', i) + 1
        s = s[:i] + '\t\t\t\t%s /* %s in Sources */,\n' % (bf, base) + s[i:]
open(P, 'w').write(s)

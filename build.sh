#!/bin/sh
# Builds bin/opengl32.dll (i686, the game is 32-bit) with llvm-mingw.
# Toolchain: $LLVM_MINGW/bin, then PATH, then .toolchain/ (downloaded here on first use).
set -eu
cd "$(dirname "$0")"

llvm_mingw_release=20261202
cc=""
if [ -n "${LLVM_MINGW:-}" ] && [ -x "$LLVM_MINGW/bin/i686-w64-mingw32-clang" ]; then
  cc="$LLVM_MINGW/bin/i686-w64-mingw32-clang"
elif command -v i686-w64-mingw32-clang >/dev/null 2>&1; then
  cc=i686-w64-mingw32-clang
else
  dir=".toolchain/llvm-mingw-$llvm_mingw_release-ucrt-macos-universal"
  if [ ! -x "$dir/bin/i686-w64-mingw32-clang" ]; then
    mkdir -p .toolchain
    echo "downloading llvm-mingw $llvm_mingw_release"
    curl -fsSL "https://github.com/mstorsjo/llvm-mingw/releases/download/$llvm_mingw_release/llvm-mingw-$llvm_mingw_release-ucrt-macos-universal.tar.xz" \
      | /usr/bin/tar -xJf - -C .toolchain
  fi
  cc="$dir/bin/i686-w64-mingw32-clang"
fi

# Every opengl32 export except the two the proxy implements becomes a jmp through shim_ptrs,
# filled from the system opengl32.dll at load.
mkdir -p build
grep -vxE 'glGetString|wglGetProcAddress' src/exports.txt > build/forwarded.txt
awk 'BEGIN { print ".text" }
     { printf ".globl _stub_%d\n_stub_%d: jmp *_shim_ptrs+%d\n", NR-1, NR-1, (NR-1)*4 }
     END { print ".data\n.globl _shim_ptrs"; printf "_shim_ptrs: .fill %d,4,0\n", NR }' build/forwarded.txt > build/stubs.S
awk 'BEGIN { print "const char *const shim_names[] = {" }
     { printf "  \"%s\",\n", $0 }
     END { printf "};\nconst unsigned shim_count = %d;\n", NR }' build/forwarded.txt > build/names.c
awk 'BEGIN { print "LIBRARY opengl32.dll\nEXPORTS" }
     { printf "%s=stub_%d\n", $0, NR-1 }
     END { print "wglGetProcAddress=shim_wglGetProcAddress@4\nglGetString=shim_glGetString@4" }' build/forwarded.txt > build/opengl32.def

"$cc" -O2 -Wall -shared -static -Isrc -o bin/opengl32.dll \
  src/glshim.c build/names.c build/stubs.S build/opengl32.def -Wl,--enable-stdcall-fixup -Wl,--no-insert-timestamp
echo "built bin/opengl32.dll"

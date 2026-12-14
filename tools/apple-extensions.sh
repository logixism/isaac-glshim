#!/bin/sh
# Regenerates src/apple_extensions.h: GL_EXTENSIONS of an accelerated legacy (2.1) context on
# this Mac, which the proxy reports instead of Wine's empty list. Needs Xcode command line tools.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/ext.c" <<'EOF'
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl.h>
#include <stdio.h>
int main(void)
{
    CGLPixelFormatAttribute attrs[] = { kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_Legacy, kCGLPFAAccelerated, 0 };
    CGLPixelFormatObj pf;
    CGLContextObj ctx;
    GLint n;
    if (CGLChoosePixelFormat(attrs, &pf, &n) || !pf || CGLCreateContext(pf, NULL, &ctx)) return 1;
    CGLSetCurrentContext(ctx);
    puts((const char *)glGetString(GL_EXTENSIONS));
    return 0;
}
EOF
xcrun clang -w -o "$tmp/ext" "$tmp/ext.c" -framework OpenGL
printf '"%s"\n' "$("$tmp/ext" | tr -s ' \n' ' ' | sed 's/ *$//')" > src/apple_extensions.h
echo "wrote src/apple_extensions.h ($(wc -w < src/apple_extensions.h | tr -d ' ') extensions)"

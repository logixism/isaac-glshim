/* opengl32.dll proxy for WineCX legacy (2.1) contexts on macOS.
 *
 * WineCX 11.17 reports no GL extensions on a legacy context and its wglGetProcAddress
 * refuses every function that needs one (glGenFramebuffers, glClampColorARB, ...), although
 * the Apple driver supports them. libepoxy then finds no provider and calls abort().
 *
 * This proxy forwards every export to the system opengl32.dll, reports the Apple legacy
 * extension list for GL_EXTENSIONS, and when Wine's wglGetProcAddress returns NULL it takes
 * the function from Wine's own extension registry (name pointer followed by thunk pointer),
 * so calls still go through Wine's thunks to the host driver.
 *
 * glshim.cfg beside this DLL (optional): "log=1" writes glshim.log. */
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <stdarg.h>

#define GL_EXTENSIONS 0x1F03

extern const char *const shim_names[];
extern const unsigned shim_count;
extern void *shim_ptrs[];

/* glGetString(GL_EXTENSIONS) of an accelerated legacy context, macOS 26 on Apple M5. */
static const char apple_legacy_extensions[] =
#include "apple_extensions.h"
;

static HMODULE backend;
static FILE *logf;
static char dir[MAX_PATH];
static CRITICAL_SECTION lookup_cs;

static void shim_log(const char *fmt, ...)
{
    va_list ap;
    if (!logf) return;
    va_start(ap, fmt);
    vfprintf(logf, fmt, ap);
    va_end(ap);
    fputc('\n', logf);
    fflush(logf);
}

/* Wine's extension registry lives in the backend image: an entry starts with a pointer to
 * the function name, followed by a pointer to its thunk in an executable section. */
static BYTE *image;
static IMAGE_SECTION_HEADER *sections;
static unsigned section_count;

static BOOL in_section(DWORD va, BOOL exec)
{
    unsigned i;
    for (i = 0; i < section_count; i++)
    {
        DWORD start = (DWORD)image + sections[i].VirtualAddress;
        if (!!(sections[i].Characteristics & IMAGE_SCN_MEM_EXECUTE) != exec) continue;
        if (va >= start && va < start + sections[i].Misc.VirtualSize) return TRUE;
    }
    return FALSE;
}

static void init_registry_scan(void)
{
    IMAGE_DOS_HEADER *dos = (IMAGE_DOS_HEADER *)backend;
    IMAGE_NT_HEADERS32 *nt = (IMAGE_NT_HEADERS32 *)((BYTE *)backend + dos->e_lfanew);
    image = (BYTE *)backend;
    sections = IMAGE_FIRST_SECTION(nt);
    section_count = nt->FileHeader.NumberOfSections;
}

static void *registry_lookup(const char *name)
{
    size_t len = strlen(name) + 1;
    unsigned i, j;

    for (i = 0; i < section_count; i++)
    {
        BYTE *start = image + sections[i].VirtualAddress, *end = start + sections[i].Misc.VirtualSize, *p;
        if (sections[i].Characteristics & IMAGE_SCN_MEM_EXECUTE) continue;
        for (p = start + 1; p + len <= end; p++)
        {
            DWORD str;
            if (p[-1] || *p != (BYTE)name[0] || memcmp(p, name, len)) continue;
            str = (DWORD)p;
            for (j = 0; j < section_count; j++)
            {
                BYTE *s = image + sections[j].VirtualAddress, *e = s + sections[j].Misc.VirtualSize, *q;
                if (sections[j].Characteristics & IMAGE_SCN_MEM_EXECUTE) continue;
                for (q = (BYTE *)(((DWORD)s + 3) & ~3); q + 8 <= e; q += 4)
                    if (((DWORD *)q)[0] == str && in_section(((DWORD *)q)[1], TRUE))
                        return (void *)((DWORD *)q)[1];
            }
        }
    }
    return NULL;
}

typedef PROC (WINAPI *PFN_wglGetProcAddress)(LPCSTR);
typedef const unsigned char *(WINAPI *PFN_glGetString)(unsigned);
static PFN_wglGetProcAddress real_wglGetProcAddress;
static PFN_glGetString real_glGetString;

PROC WINAPI shim_wglGetProcAddress(LPCSTR name)
{
    PROC p = real_wglGetProcAddress(name);

    if (!p && name && (name[0] == 'g' || name[0] == 'w') && real_glGetString(GL_EXTENSIONS))
    {
        EnterCriticalSection(&lookup_cs);
        p = (PROC)registry_lookup(name);
        LeaveCriticalSection(&lookup_cs);
        shim_log("wglGetProcAddress %s from registry %p", name, p);
    }
    else shim_log("wglGetProcAddress %s %p", name, p);
    return p;
}

const unsigned char *WINAPI shim_glGetString(unsigned name)
{
    const unsigned char *s = real_glGetString(name);
    if (name == GL_EXTENSIONS && s) return (const unsigned char *)apple_legacy_extensions;
    return s;
}

static void read_config(void)
{
    char path[MAX_PATH], line[512];
    FILE *f;
    snprintf(path, sizeof(path), "%s\\glshim.cfg", dir);
    if (!(f = fopen(path, "r"))) return;
    while (fgets(line, sizeof(line), f))
    {
        line[strcspn(line, "\r\n")] = 0;
        if (!strcmp(line, "log=1") && !logf)
        {
            snprintf(path, sizeof(path), "%s\\glshim.log", dir);
            logf = fopen(path, "w");
        }
    }
    fclose(f);
}

static BOOL init(HINSTANCE self)
{
    char path[MAX_PATH];
    unsigned i;
    char *slash;
    UINT n;

    GetModuleFileNameA(self, dir, sizeof(dir));
    if ((slash = strrchr(dir, '\\'))) *slash = 0;
    read_config();

    n = GetSystemDirectoryA(path, sizeof(path));
    if (!n || n > sizeof(path) - 16) return FALSE;
    strcat(path, "\\opengl32.dll");

    if (!(backend = LoadLibraryA(path)) || backend == self)
    {
        shim_log("could not load backend %s", path);
        return FALSE;
    }
    shim_log("backend %s", path);
    for (i = 0; i < shim_count; i++) shim_ptrs[i] = (void *)GetProcAddress(backend, shim_names[i]);
    real_wglGetProcAddress = (PFN_wglGetProcAddress)GetProcAddress(backend, "wglGetProcAddress");
    real_glGetString = (PFN_glGetString)GetProcAddress(backend, "glGetString");
    InitializeCriticalSection(&lookup_cs);
    init_registry_scan();
    return real_wglGetProcAddress && real_glGetString;
}

BOOL WINAPI DllMain(HINSTANCE self, DWORD reason, LPVOID reserved)
{
    if (reason == DLL_PROCESS_ATTACH)
    {
        DisableThreadLibraryCalls(self);
        return init(self);
    }
    return TRUE;
}

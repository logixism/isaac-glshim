# isaac-glshim

Fix for **The Binding of Isaac: Repentance+** (Steam app 250900) not starting on a Mac under
[Bridgeplay](https://github.com/raymondchins/Bridgeplay) (WineCX 11.17). The game keeps rendering
on the GPU through Apple's OpenGL.

## Symptom

- The game quits about 30 seconds after Play, with no window.
- Bridgeplay's run log (`steamapps/compatdata/250900/bridgeplay-run.log`) shows
  `exit status 3 ... the game quit by itself (likely abort() in the C runtime ...)`.
- The game's `log.txt` (`compatdata/250900/pfx/drive_c/users/steamuser/Documents/My Games/Binding of Isaac Repentance+/log.txt`)
  stops after two lines:
  ```
  [INFO] - OpenGL version 2.1 Metal - 91.7
  [INFO] - GLSL version 1.20
  ```

## Cause

1. Isaac creates a legacy OpenGL context. On macOS, legacy means 2.1.
2. WineCX 11.17 reports **no GL extensions** on that context, 32-bit and 64-bit alike: `glGetString(GL_EXTENSIONS)` returns
   only `WGL_EXT_extensions_string WGL_EXT_swap_control`. Its `wglGetProcAddress` then returns NULL for
   every function that needs an extension, such as `glGenFramebuffers`, `glGenFramebuffersEXT` and `glClampColorARB`.
   Apple's driver does support them on a legacy context (`GL_ARB_framebuffer_object`, `GL_EXT_framebuffer_object`,
   `GL_ARB_color_buffer_float`, ...).
3. `isaac-ng.exe` (v1.9.7.20) loads GL through libepoxy. With GL 2.1 and no extensions, epoxy finds no provider for
   `glGenFramebuffers` and calls `abort()`, which exits with status 3.

The `HKCU\Software\Wine\OpenGL\EnabledExtensions` registry setting does not bring the extensions back.

## Fix

`bin/opengl32.dll` is a 32-bit proxy that sits in the game folder and is loaded instead of Wine's
opengl32 (`DLLOVERRIDES=opengl32=n,b` in Bridgeplay's per-game conf). It:

- forwards every opengl32 export to the system `opengl32.dll` (Wine's);
- answers `glGetString(GL_EXTENSIONS)` with the Apple legacy-context extension list
  (`src/apple_extensions.h`);
- when Wine's `wglGetProcAddress` returns NULL, takes the function from Wine's own extension registry inside
  its `opengl32.dll`: an entry is a pointer to the function name followed by a pointer to Wine's thunk.
  Calls still go through Wine's thunks to the host driver.

The game then uses only GL 2.0 core, FBO functions and `glClampColorARB`.

## Install on a Mac

Requirements: Bridgeplay is set up and the game is installed in Steam.

```sh
git clone https://github.com/logixism/isaac-glshim ~/Documents/code/isaac-glshim
cd ~/Documents/code/isaac-glshim
./install.sh
```

`install.sh`:

- finds the game folder in your Steam library folders (`ISAAC_DIR=/path/to/The Binding of Isaac Rebirth`
  overrides the search);
- copies `bin/opengl32.dll` and `stage.sh` to `~/Library/Application Support/isaac-glshim/`;
- installs the LaunchAgent `local.isaac-glshim`, which runs `stage.sh` at login and whenever the game folder
  changes;
- runs `stage.sh` once.

`stage.sh` copies the proxy into the game folder when it is missing or different, and makes sure
`~/Library/Application Support/bridgeplay/gamefixes/250900.conf` has `opengl32=n,b` in `DLLOVERRIDES`. It
logs what it changes to `~/Library/Application Support/isaac-glshim/stage.log`.

Then press Play in Steam. `log.txt` should continue past the GLSL line with `Framebuffer ID: 1`.

### What it survives

- **Steam updates and "Verify integrity":** Steam leaves files that are not in the game's depots alone.
  The agent restores the proxy if it does go missing.
- **Reinstalling to the same library:** the agent restores the proxy when the folder comes back.
- **Moving the game to another library folder:** run `./install.sh` again.

## Uninstall

```sh
./uninstall.sh
```

This removes the agent, the proxy from the game folder, and `opengl32=n,b` from the Bridgeplay conf. The conf
is deleted when nothing else is left in it.

## Build

```sh
./build.sh                  # writes bin/opengl32.dll
./tools/apple-extensions.sh # optional: regenerate src/apple_extensions.h on this Mac (needs Xcode CLT)
```

`build.sh` uses llvm-mingw from `$LLVM_MINGW`, then `PATH`, and otherwise downloads release 20261202 into
`.toolchain/`. It generates a jump stub for each name in `src/exports.txt` (Wine's opengl32 export list),
except `glGetString` and `wglGetProcAddress`, which `src/glshim.c` implements.

## Debugging

- Create `glshim.cfg` containing `log=1` in the game folder. Each launch then writes `glshim.log` beside it,
  with every `wglGetProcAddress` call and whether it came from Wine or from the registry fallback.
  `stage.sh` leaves both files alone.
- Wine tracing: add `WINEDEBUG=+timestamp,+opengl,+wgl,+msvcrt` to the Bridgeplay conf. Output goes to
  `~/Library/Application Support/bridgeplay/launchers/250900/bridgeplay-wine.log`. Without the proxy, the
  abort shows up as three `vsnscanf_l "2.1 Metal - 91.7" ("%i.%i")` lines followed by `msvcrt:abort`.

## Alternatives tried

| Approach | Result |
|---|---|
| Mesa llvmpipe (`pal1000/mesa-dist-win` 26.3.1, release-msvc x86, `GALLIUM_DRIVER=llvmpipe`) | Runs, but renders on the CPU and lags |
| Mesa release-mingw x86 | No llvmpipe in that build: `SetPixelFormat` fails, then GLFW `The driver does not appear to support OpenGL` |
| Mesa zink (GL on Vulkan on MoltenVK) | Crashes: `err:vulkan:vkGetPhysicalDeviceProperties2 Exception 0xc0000005 in Unix call` (32-bit winevulkan) |
| `EnabledExtensions` in `HKCU\Software\Wine\OpenGL` | No change |

## When to remove it

If a later Bridgeplay engine reports GL extensions on legacy contexts, the proxy is no longer needed. Run
`./uninstall.sh` and check that the game still starts.

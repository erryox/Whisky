# One Dock entry for Windows Steam

Patch 0009 makes the Steam bootstrapper an accessory application. Its
dialogs can take focus, and the web helper keeps the library's Dock entry.
The driver checks the Windows image path itself, even after Steam restarts.
Only `steam.exe` in a folder named `Steam` or next to `steamclient.dll`
qualifies. Games under `steamapps/common` keep their own entries.

Whisky downloads a prebuilt runtime. Building the app alone does not patch
that runtime. To include the change in a new runtime, copy the accompanying patch files into
the [winecx-gptk](https://github.com/frankea/winecx-gptk) builder's
`patches/` directory before running its build workflow. It applies the
patches to [winecx](https://github.com/dappermint/winecx) before compilation.
The tested winecx revision is `9f3f6447844add700bc0dde650e4f398fd5f69ab`.

## Verification

Use a separate bottle. Confirm that an update dialog can take keyboard
focus and that the library is the only Steam entry in the Dock and the
application switcher. Minimize and restore the library. Start a game
and verify that it retains a separate entry.

Repeat with a custom Steam folder containing `steamclient.dll`. A different
program named `steam.exe` outside the client directory and a game named
`steamapps/common/Steam/steam.exe` should both keep their own entries.

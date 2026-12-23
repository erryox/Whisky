# Dock and menu bar names

WhiskyWine 4.8.11 supports scoped labels through `WINE_APP_DISPLAY_NAME`
and `WINE_APP_IDENTITY_EXE`. The changes in Whisky use these variables
with the existing runtime. The companion patches below fix two cases
where the stock loader can display a different label.

Patch 0011 preserves long UTF-8 labels and XML characters in the loader's
embedded application name. Whisky uses the saved pin name for both the
Dock and the application menu. New pins default to Steam for the client,
then use ProductName, FileDescription or the filename without its extension.

Patch 0012 keeps the case of the label in the Dock. The application menu
gets the label directly, but Launch Services also resolves the loader's
path. A distinct APFS clone prevents one hard link from borrowing another
link's spelling. Volumes without cloning support retain the link fallback.

Whisky downloads a prebuilt runtime. Building the app alone does not patch
that runtime. To include the change in a new runtime, copy the accompanying patch files into
the [winecx-gptk](https://github.com/frankea/winecx-gptk) builder's
`patches/` directory before running its build workflow. It applies the
patches to [winecx](https://github.com/dappermint/winecx) before compilation.
The tested winecx revision is `9f3f6447844add700bc0dde650e4f398fd5f69ab`.

## Verification

On a case-insensitive APFS volume, launch Steam with its pin named `Steam`.
Confirm that the Dock tooltip and application menu both read `Steam`, even
though the bootstrapper is `steam.exe`. Quit the client completely, rename
the pin to `STEAM`, and relaunch without clearing the loader cache. Verify
both labels again. Repeat with an unrelated program to check case-only
renames. The UI process's name and bundle path in `lsappinfo list` should
use the same spelling.

Also test a long label containing XML characters, such as
`Проверка имени & графики 🎮`.

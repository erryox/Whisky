//
//  WineDock.swift
//  WhiskyKit
//
//  This file is part of Whisky.
//
//  Whisky is free software: you can redistribute it and/or modify it under the terms
//  of the GNU General Public License as published by the Free Software Foundation,
//  either version 3 of the License, or (at your option) any later version.
//
//  Whisky is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
//  without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
//  See the GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License along with Whisky.
//  If not, see https://www.gnu.org/licenses/.
//

import Foundation

extension PinnedProgram {
    /// Generate a default only when there is no saved label.
    public static func suggestedName(for url: URL, peFile: PEFile? = nil) -> String {
        if isSteamClient(url) { return "Steam" }
        if url.pathExtension.lowercased() == "exe",
           let file = peFile ?? (try? PEFile(url: url)),
           let title = file.versionDisplayName() {
            return title
        }
        return url.deletingPathExtension().lastPathComponent
    }

    fileprivate static func isSteamClient(_ url: URL) -> Bool {
        guard url.lastPathComponent.lowercased() == "steam.exe",
              LauncherType.detect(from: url) == .steam else { return false }
        let folder = url.deletingLastPathComponent()
        return folder.lastPathComponent.lowercased() == "steam" ||
            FileManager.default.fileExists(atPath: folder.appending(path: "steamclient.dll").path)
    }
}

/// Dock and application-menu identity for one launch. Wine handles window visibility.
enum WineDock {
    @MainActor
    static func apply(to environment: inout [String: String], executable url: URL, bottle: Bottle) async {
        // The same owner scopes both names and custom icons. Never redirect
        // someone else's override or narrow an explicitly unscoped icon.
        let owner = PinnedProgram.isSteamClient(url) ? "steamwebhelper.exe" : url.lastPathComponent
        let configuredOwner = environment["WINE_APP_IDENTITY_EXE"]
        guard configuredOwner?.caseInsensitiveCompare(owner) == .orderedSame ||
                (configuredOwner == nil && environment["WINE_APP_ICON_PATH"] == nil)
        else { return }

        if environment["WINEDLLPATH"] == nil {
            // This winecx loader creates named links only with WINEDLLPATH.
            let path = WhiskyWineInstaller.libraryFolder.appending(path: "Wine/lib/wine").path(percentEncoded: false)
            guard !path.contains(":") else { return }
            environment["WINEDLLPATH"] = path
        }

        let pin = bottle.settings.pin(for: url)
        if let name = clean(pin?.name) ?? clean(environment["WINE_APP_DISPLAY_NAME"]) {
            environment["WINE_APP_DISPLAY_NAME"] = name
        } else {
            let suggested = await Task.detached(priority: .userInitiated) {
                PinnedProgram.suggestedName(for: url)
            }.value
            environment["WINE_APP_DISPLAY_NAME"] = clean(suggested)
                ?? clean(url.deletingPathExtension().lastPathComponent)
        }
        environment["WINE_APP_IDENTITY_EXE"] = configuredOwner ?? owner
    }

    /// winecx uses the display name as a single file name in its loader cache.
    private static func clean(_ value: String?) -> String? {
        guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, !name.hasPrefix("."), name.utf8.count <= 255,
              name.caseInsensitiveCompare("ntdll.so") != .orderedSame,
              name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return name.replacingOccurrences(of: "/", with: "∕")
    }
}

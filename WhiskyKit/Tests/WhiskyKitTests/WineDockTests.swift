//
//  WineDockTests.swift
//  WhiskyKitTests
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
import Testing
@testable import WhiskyKit

@MainActor
@Suite("Wine Dock names")
final class WineDockTests {
    private let tempRoot = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    deinit {
        try? FileManager.default.removeItem(at: tempRoot)
    }

    private func makeBottle() throws -> Bottle {
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        return Bottle(bottleUrl: tempRoot, inFlight: false, isAvailable: true)
    }

    private func makeExecutable(_ relativePath: String, in bottle: Bottle) throws -> URL {
        let url = bottle.url.appending(path: "drive_c").appending(path: relativePath)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data("MZ".utf8).write(to: url)
        return url
    }

    private func steam(in bottle: Bottle) throws -> URL {
        try makeExecutable("Program Files (x86)/Steam/steam.exe", in: bottle)
    }

    @Test("A Steam pin gets a suggested name once and keeps even a filename-like rename")
    func savedName() async throws {
        let bottle = try makeBottle()
        let url = try steam(in: bottle)
        let program = Program(url: url, bottle: bottle)
        program.pinned = true
        #expect(bottle.settings.pins.first?.name == "Steam")
        bottle.settings.pins[0].name = "steam"
        let data = try PropertyListEncoder().encode(bottle.settings.pins)
        bottle.settings.pins = try PropertyListDecoder().decode([PinnedProgram].self, from: data)
        let env = await Wine.launchEnvironment(
            for: url, bottle: bottle, backend: .dxvk, runtimeVersion: .init(4, 8, 11)
        )
        #expect(env["WINE_APP_DISPLAY_NAME"] == "steam")
    }

    @Test("Steam's Dock name belongs to the UI helper, including when the client starts a game")
    func displayNameTargetsSteamUI() async throws {
        let bottle = try makeBottle()
        let client = try makeExecutable("Steam/StEaM.ExE", in: bottle)
        for descendants in [nil, ["Game.exe"]] {
            let env = await Wine.launchEnvironment(
                for: client, bottle: bottle, backend: .dxvk,
                descendantExecutables: descendants, runtimeVersion: .init(4, 8, 11)
            )
            #expect(env["WINE_APP_DISPLAY_NAME"] == "Steam")
            #expect(env["WINE_APP_IDENTITY_EXE"] == "steamwebhelper.exe")
            let dlls = WhiskyWineInstaller.libraryFolder.appending(path: "Wine/lib/wine")
            #expect(env["WINEDLLPATH"] == dlls.path(percentEncoded: false))
        }
    }

    @Test("The Steam name excludes games and unrelated files named steam.exe")
    func displayNameIsSpecificToSteam() async throws {
        let bottle = try makeBottle()
        for path in ["Steam/steamwebhelper.exe", "Steam/other.exe", "SteamSetup.exe",
                     "Steam/steamapps/common/Game/steam.exe", "Games/steam.exe", "Games/game.exe"] {
            let env = await Wine.launchEnvironment(
                for: try makeExecutable(path, in: bottle), bottle: bottle, backend: .dxvk,
                runtimeVersion: .init(4, 8, 11)
            )
            let file = URL(filePath: path)
            #expect(env["WINE_APP_DISPLAY_NAME"] == file.deletingPathExtension().lastPathComponent)
            #expect(env["WINE_APP_IDENTITY_EXE"] == file.lastPathComponent)
        }
        let old = await Wine.launchEnvironment(
            for: try steam(in: bottle), bottle: bottle, backend: .dxvk, runtimeVersion: .init(3, 1, 1)
        )
        #expect(old["WINE_APP_DISPLAY_NAME"] == nil)
        #expect(old["WINEDLLPATH"] == nil)
    }

    @Test("A saved pin supplies the name even when the environment specifies a different label")
    func customSteamName() async throws {
        let bottle = try makeBottle()
        let client = try steam(in: bottle)
        bottle.settings.pins = [PinnedProgram(name: "Мой Steam", url: client)]
        for (settings, expected) in [([:], "Мой Steam"), (["WINE_APP_DISPLAY_NAME": "Custom"], "Мой Steam")] {
            let env = await Wine.launchEnvironment(
                for: client, bottle: bottle, backend: .dxvk, environment: settings, runtimeVersion: .init(4, 8, 11)
            )
            #expect(env["WINE_APP_DISPLAY_NAME"] == expected)
            #expect(env["WINE_APP_IDENTITY_EXE"] == "steamwebhelper.exe")
        }
        bottle.settings.pins = []
        let unpinned = await Wine.launchEnvironment(
            for: client, bottle: bottle, backend: .dxvk, environment: ["WINE_APP_DISPLAY_NAME": "Custom"],
            runtimeVersion: .init(4, 8, 11)
        )
        #expect(unpinned["WINE_APP_DISPLAY_NAME"] == "Custom")
        bottle.settings.pins = [PinnedProgram(name: "Imported", url: client)]
        let automatic = await Wine.launchEnvironment(
            for: client, bottle: bottle, backend: .dxvk, runtimeVersion: .init(4, 8, 11)
        )
        #expect(automatic["WINE_APP_DISPLAY_NAME"] == "Imported")
    }

    @Test("A custom owner or unscoped icon keeps its original scope")
    func displayNameRespectsOverrides() async throws {
        let bottle = try makeBottle()
        let client = try steam(in: bottle)
        for settings in [["WINE_APP_IDENTITY_EXE": "Game.exe"],
                         ["WINE_APP_IDENTITY_EXE": ""], ["WINE_APP_ICON_PATH": "/tmp/custom.png"]] {
            let env = await Wine.launchEnvironment(
                for: client, bottle: bottle, backend: .dxvk, environment: settings, runtimeVersion: .init(4, 8, 11)
            )
            for name in ["WINE_APP_DISPLAY_NAME", "WINE_APP_IDENTITY_EXE", "WINE_APP_ICON_PATH", "WINEDLLPATH"] {
                #expect(env[name] == settings[name])
            }
        }
        let explicit = ["WINE_APP_IDENTITY_EXE": "SteamWebHelper.EXE", "WINEDLLPATH": "/custom:/second"]
        let env = await Wine.launchEnvironment(
            for: client, bottle: bottle, backend: .dxvk, environment: explicit, runtimeVersion: .init(4, 8, 11)
        )
        #expect(env["WINE_APP_DISPLAY_NAME"] == "Steam")
        #expect(env["WINEDLLPATH"] == explicit["WINEDLLPATH"])
        #expect(env["WINE_APP_IDENTITY_EXE"] == explicit["WINE_APP_IDENTITY_EXE"])
    }
}

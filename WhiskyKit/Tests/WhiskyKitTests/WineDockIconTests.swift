//
//  WineDockIconTests.swift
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

import AppKit
import Testing
@testable import WhiskyKit

@Suite("Wine Dock icons")
@MainActor
struct WineDockIconTests {
    @Test("The packaged mask matches winecx's relative lookup and content rectangle")
    func packagedMask() throws {
        let root = try #require(Wine.dockIconRoot)
        #expect(root.hasPrefix("/"))
        let directory = URL(filePath: root, directoryHint: .isDirectory)
        let mask = directory.deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Resources/app-icon-roundrect-mask.png")
        let image = try #require(NSBitmapImageRep(data: Data(contentsOf: mask)))
        #expect(image.pixelsWide == 1024)
        #expect(image.pixelsHigh == 1024)

        for edge in [99, 924] {
            #expect(image.colorAt(x: edge, y: 512)?.alphaComponent == 0)
            #expect(image.colorAt(x: 512, y: edge)?.alphaComponent == 0)
        }
        #expect(image.colorAt(x: 100, y: 100)?.alphaComponent == 0)
        for edge in [100, 923] {
            #expect(image.colorAt(x: edge, y: 512)?.alphaComponent == 1)
            #expect(image.colorAt(x: 512, y: edge)?.alphaComponent == 1)
        }
        // Icon Composer shades the rim, so sample the white fill just inside it.
        for xCoord in [116, 512, 907] {
            let color = try #require(image.colorAt(x: xCoord, y: 512)?.usingColorSpace(.sRGB))
            #expect(color.alphaComponent == 1)
            #expect(color.redComponent > 0.99 && color.greenComponent > 0.99 && color.blueComponent > 0.99)
        }
    }

    @Test("Wine can use the mask without assigning the launcher's identity to child programs")
    func launchEnvironment() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let bottle = Bottle(bottleUrl: url, inFlight: false, isAvailable: true)
        let defaults = Wine.constructWineEnvironment(for: bottle)
        #expect(defaults["CX_ROOT"] == (ProcessInfo.processInfo.environment["CX_ROOT"] ?? Wine.dockIconRoot))
        #expect(defaults["WINE_APP_ICON_PATH"] == nil)
        #expect(defaults["WINE_APP_IDENTITY_EXE"] == nil)

        for root in ["", "/Users/Test User/Мой Wine #1%"] {
            let custom = ["CX_ROOT": root, "WINE_APP_ICON_PATH": "/Users/Test User/icon.png"]
            let environment = Wine.constructWineEnvironment(for: bottle, environment: custom)
            #expect(environment["CX_ROOT"] == root)
            #expect(environment["WINE_APP_ICON_PATH"] == custom["WINE_APP_ICON_PATH"])
        }
    }
}

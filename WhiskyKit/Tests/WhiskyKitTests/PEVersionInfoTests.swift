//
//  PEVersionInfoTests.swift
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
@testable import WhiskyKit
import XCTest

final class PEVersionInfoTests: XCTestCase {
    func testProductWinsAcrossLanguagesAndStringTables() throws {
        let english = table("040904B0", [field("FileDescription", "Client")])
        let russian = table("041904B0", [field("ProductName", "  Пример 🎮 \n")])
        XCTAssertEqual(try name(image([version([english, russian])])), "Пример 🎮")
        XCTAssertEqual(try name(image([version([english]), version([russian])])), "Пример 🎮")
    }

    func testSectionFallbackAndBlankProduct() throws {
        let strings = table("040904E4", [
            field("ProductName", " \t "), field("InternalName", "Ignored"),
            field("FileDescription", "  Steam\0ignored")
        ])
        XCTAssertEqual(try name(image([version([strings])], useDirectory: false)), "Steam")
    }

    func testMissingOrUnrelatedMetadata() throws {
        let empty = version([table("040904B0", [field("ProductName", ""), field("CompanyName", "Valve")])])
        XCTAssertNil(try name(image([empty])))
        XCTAssertNil(try name(PEBuilder.createMinimalPE32Plus()))
        let unrelated = version([table("040904B0", [field("ProductName", "Not a version resource")])])
        XCTAssertNil(try name(image([unrelated], type: 3)))
        XCTAssertNil(try name(image([block("VS_VERSION_INFO", children: [field("ProductName", "Wrong level")])])))
    }

    func testBrokenFieldsStayInsideTheirBlocks() throws {
        var overlong = field("ProductName", "Bad")
        overlong.put(UInt16.max, at: 2)
        var unterminated = Data(repeating: 0x41, count: 16)
        unterminated.put(UInt16(16), at: 0)
        let strings = table("040904B0", [overlong, unterminated, field("FileDescription", "Valid")])
        XCTAssertEqual(try name(image([version([strings])])), "Valid")
        for length: UInt16 in [0, 1, 7, UInt16.max] {
            var broken = field("ProductName", "Invalid")
            broken.put(length, at: 0)
            XCTAssertNil(try name(image([version([table("040904B0", [broken])])])))
        }
    }

    func testTruncatedAndOversizedResources() throws {
        let valid = version([table("040904B0", [field("ProductName", "Game")])])
        var badRoot = valid
        badRoot.put(UInt16.max, at: 0)
        XCTAssertEqual(try name(image([badRoot, valid])), "Game")
        var bytes = image([valid])
        bytes.removeLast()
        XCTAssertNil(try name(bytes))
        bytes.put(UInt32.max, at: 0x220 + 72 + 4)
        XCTAssertNil(try name(bytes))
        bytes = image([valid])
        bytes.put(UInt32.max, at: 0x220 + 72)
        XCTAssertNil(try name(bytes))
    }

    @MainActor
    func testGenerateNameOnceFromProductThenDescriptionThenFileStem() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bottle = Bottle(bottleUrl: root, inFlight: false, isAvailable: true)
        let url = root.appending(path: "game.x64.exe")
        let product = field("ProductName", "Мой продукт")
        let description = field("FileDescription", "From description")
        for (fields, expected) in [([product, description], "Мой продукт"),
                                   ([description], "From description"), ([], "game.x64")] {
            try image([version([table("040904B0", fields)])]).write(to: url)
            bottle.settings.pins = []
            let program = Program(url: url, bottle: bottle)
            program.pinned = true
            XCTAssertEqual(bottle.settings.pins.first?.name, expected)
            // Changing the EXE must not change the stored label on the next launch.
            try Data("MZ".utf8).write(to: url)
            let env = await Wine.launchEnvironment(
                for: url, bottle: bottle, backend: .dxvk, runtimeVersion: .init(4, 8, 11)
            )
            XCTAssertEqual(env["WINE_APP_DISPLAY_NAME"], expected)
            XCTAssertEqual(env["WINE_APP_IDENTITY_EXE"], "game.x64.exe")
        }
    }

    private func name(_ data: Data) throws -> String? {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).exe")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try PEFile(url: url).versionDisplayName()
    }

    // A PE32 with a type -> name -> languages directory. Exercise an RVA
    // inside a differently named section as well as the .rsrc convention.
    private func image(_ versions: [Data], useDirectory: Bool = true, type: UInt32 = 16) -> Data {
        var imageBytes = PEBuilder.createMinimalPE32()
        imageBytes.removeLast(40)
        imageBytes.append(PEBuilder.createSectionHeader(
            name: useDirectory ? ".data" : ".rsrc", virtualSize: 0x1000, virtualAddress: 0x1000
        ))
        let root = useDirectory ? 0x220 : 0x200
        let dataEntries = 64 + versions.count * 8
        var directory = Data(count: dataEntries + versions.count * 16)
        directory.put(UInt16(1), at: 14)
        directory.put(type, at: 16)
        directory.put(UInt32(0x8000_0018), at: 20)
        directory.put(UInt16(1), at: 24 + 14)
        directory.put(UInt32(1), at: 24 + 16)
        directory.put(UInt32(0x8000_0030), at: 24 + 20)
        directory.put(UInt16(versions.count), at: 48 + 14)
        let rootRVA = 0x1000 + root - 0x200
        for (index, version) in versions.enumerated() {
            let entry = dataEntries + index * 16
            directory.put(UInt32(0x409 + index), at: 64 + index * 8)
            directory.put(UInt32(entry), at: 68 + index * 8)
            directory.padDWORD()
            directory.put(UInt32(rootRVA + directory.count), at: entry)
            directory.put(UInt32(version.count), at: entry + 4)
            directory.append(version)
        }
        if useDirectory {
            let optional = 0x80 + 24
            imageBytes.put(UInt32(16), at: optional + 92)
            imageBytes.put(UInt32(rootRVA), at: optional + 96 + 16)
            imageBytes.put(UInt32(directory.count), at: optional + 96 + 20)
        }
        imageBytes.append(Data(count: root - imageBytes.count))
        imageBytes.append(directory)
        return imageBytes
    }

    private func version(_ tables: [Data]) -> Data {
        block("VS_VERSION_INFO", binary: true, value: Data(count: 52), children: [
            block("VarFileInfo"), block("StringFileInfo", children: tables)
        ])
    }

    private func table(_ language: String, _ fields: [Data]) -> Data {
        block(language, children: fields)
    }

    private func field(_ key: String, _ value: String) -> Data {
        block(key, value: utf16(value))
    }

    private func utf16(_ string: String) -> Data {
        var bytes = Data()
        for word in (string + "\0").utf16 {
            withUnsafeBytes(of: word.littleEndian) { bytes.append(contentsOf: $0) }
        }
        return bytes
    }

    private func block(_ key: String, binary: Bool = false, value: Data = Data(), children: [Data] = []) -> Data {
        var bytes = Data(count: 6)
        bytes.put(UInt16(binary ? value.count : value.count / 2), at: 2)
        bytes.put(UInt16(binary ? 0 : 1), at: 4)
        bytes.append(utf16(key))
        bytes.padDWORD()
        bytes.append(value)
        for child in children {
            bytes.padDWORD()
            bytes.append(child)
        }
        bytes.put(UInt16(bytes.count), at: 0)
        return bytes
    }
}

private extension Data {
    mutating func put(_ value: some FixedWidthInteger, at offset: Int) {
        Swift.withUnsafeBytes(of: value.littleEndian) { replaceSubrange(offset ..< offset + $0.count, with: $0) }
    }

    mutating func padDWORD() {
        while count % 4 != 0 { append(0) }
    }
}

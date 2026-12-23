//
//  VersionInfo.swift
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

extension PEFile {
    /// The first nonempty ProductName in the executable's VERSIONINFO resources,
    /// falling back to FileDescription only after looking through all languages.
    public func versionDisplayName() -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), let root = versionResourceRoot(fileSize: size) else { return nil }
        let resources = ResourceDirectoryTable(
            handle: handle, pointerToRawData: root, types: [.version], fileName: url.lastPathComponent
        )

        // Bound total reads even if many language entries alias the same payload.
        var description: String?
        for entry in resources.allEntries.prefix(64) {
            guard let offset = versionResourceOffset(entry, fileSize: size),
                  (try? handle.seek(toOffset: offset)) != nil,
                  let data = try? handle.read(upToCount: Int(entry.size)), data.count == Int(entry.size),
                  let version = VersionBlock(data, at: 0, limit: data.count), version.key == "VS_VERSION_INFO"
            else { continue }
            for info in version.children(in: data) where info.key == "StringFileInfo" {
                for table in info.children(in: data) {
                    for field in table.children(in: data) {
                        guard let text = field.text else { continue }
                        if field.key == "ProductName" { return text }
                        if field.key == "FileDescription", description == nil { description = text }
                    }
                }
            }
        }
        return description
    }

    private func versionResourceRoot(fileSize: UInt64) -> UInt64? {
        if let directory = optionalHeader?.dataDirectory(.resourceTable) {
            return Self.fileOffset(forRVA: directory.virtualAddress, sections: sections, fileSize: fileSize)
        }
        guard let section = sections.first(where: { $0.name == ".rsrc" }),
              UInt64(section.pointerToRawData) < fileSize else { return nil }
        return UInt64(section.pointerToRawData)
    }

    private func versionResourceOffset(_ entry: ResourceDataEntry, fileSize: UInt64) -> UInt64? {
        // wLength is a WORD. Allow a final padding byte and require the entire
        // payload to be backed by contiguous file data, not a virtual tail.
        guard (8 ... 65_536).contains(entry.size),
              let last = UInt32(exactly: UInt64(entry.dataRVA) + UInt64(entry.size) - 1),
              let start = Self.fileOffset(forRVA: entry.dataRVA, sections: sections, fileSize: fileSize),
              Self.fileOffset(forRVA: last, sections: sections, fileSize: fileSize) == start + UInt64(entry.size) - 1
        else { return nil }
        return start
    }
}

/// A single VS_VERSIONINFO block. All offsets are relative to the resource.
/// Values and children start on DWORD boundaries. A binary value's length is
/// measured in bytes, a string's in UTF-16 code units.
/// https://learn.microsoft.com/windows/win32/menurc/vs-versioninfo
private struct VersionBlock {
    let key: String
    let text: String?
    let childrenStart: Int
    let end: Int

    init?(_ data: Data, at start: Int, limit: Int) {
        guard start + 8 <= limit else { return nil }
        let end = start + data.versionWord(at: start)
        guard end >= start + 8, end <= limit else { return nil }
        let keyStart = start + 6
        var cursor = keyStart
        while cursor + 2 <= end, data.versionWord(at: cursor) != 0 { cursor += 2 }
        guard cursor + 2 <= end,
              let key = String(data: data[keyStart ..< cursor], encoding: .utf16LittleEndian)
        else { return nil }

        let valueStart = (cursor + 2 + 3) & ~3
        let isText = data.versionWord(at: start + 4) == 1
        let length = data.versionWord(at: start + 2) * (isText ? 2 : 1)
        let valueEnd = valueStart + length
        guard length == 0 || valueEnd <= end else { return nil }
        self.key = key
        self.end = end
        childrenStart = (valueEnd + 3) & ~3
        if isText, length > 0, key == "ProductName" || key == "FileDescription",
           let value = String(data: data[valueStart ..< valueEnd], encoding: .utf16LittleEndian) {
            let trimmed = value.prefix(while: { $0 != "\0" }).trimmingCharacters(in: .whitespacesAndNewlines)
            text = trimmed.isEmpty ? nil : trimmed
        } else {
            text = nil
        }
    }

    /// Skip malformed fields if their declared length still leads to a sibling.
    func children(in data: Data) -> [VersionBlock] {
        var blocks: [VersionBlock] = []
        var offset = childrenStart
        while offset + 8 <= end {
            let length = data.versionWord(at: offset)
            guard length >= 8, offset + length <= end else { break }
            if let child = VersionBlock(data, at: offset, limit: end) { blocks.append(child) }
            offset = (offset + length + 3) & ~3
        }
        return blocks
    }
}

private extension Data {
    func versionWord(at offset: Int) -> Int {
        Int(self[offset]) | (Int(self[offset + 1]) << 8)
    }
}

import Foundation
import simd

/// A page on disk: the lines on it, packed. The layout is written down in README.md, so that the notes can be read
/// without this app.
enum PageFile {
    struct Damaged: Error {}

    private static let mark: [UInt8] = Array("RULED".utf8)
    private static let version: UInt8 = 1

    static func pack(_ strokes: [Stroke]) throws -> Data {
        var plain = Data()
        plain.reserveCapacity(strokes.reduce(64) { $0 + 32 + $1.nodes.count * 18 })
        plain.put(UInt32(strokes.count))
        for s in strokes {
            withUnsafeBytes(of: s.id.uuid) { plain.append(contentsOf: $0) }
            plain.put(s.tool.rawValue)
            plain.put(s.grade.rawValue)
            plain.put(s.make)
            plain.put(s.seed)
            plain.put(UInt32(s.nodes.count))
            // One property after the other: neighbours are alike, and that packs well.
            for n in s.nodes { plain.put(n.x.bitPattern) }
            for n in s.nodes { plain.put(n.y.bitPattern) }
            for n in s.nodes { plain.put(share(n.force, 1)) }
            for n in s.nodes { plain.put(share(n.altitude, .pi / 2)) }
            for n in s.nodes { plain.put(share(n.azimuth - floor(n.azimuth / (2 * .pi)) * 2 * .pi, 2 * .pi)) }
            for n in s.nodes { plain.put(n.time.bitPattern) }
        }
        var file = Data(mark + [version])
        file.put(UInt32(plain.count))
        file.append(try (plain as NSData).compressed(using: .lzfse) as Data)
        return file
    }

    static func unpack(_ file: Data) throws -> [Stroke] {
        guard file.count > 10, Array(file.prefix(5)) == mark, file[file.startIndex + 5] == version else { throw Damaged() }
        var head = Reader(file.dropFirst(6))
        let size = Int(try head.take(UInt32.self))
        guard let plain = try? (Data(file.dropFirst(10)) as NSData).decompressed(using: .lzfse) as Data, plain.count == size else { throw Damaged() }
        var r = Reader(plain)
        let count = Int(try r.take(UInt32.self))
        var strokes: [Stroke] = []
        strokes.reserveCapacity(min(count, 100_000))
        for _ in 0 ..< count {
            let id = UUID(uuid: try r.take(uuid_t.self))
            guard let tool = Tool(rawValue: try r.take(UInt8.self)), let grade = Grade(rawValue: try r.take(UInt8.self)) else { throw Damaged() }
            let make = try r.take(UInt16.self)
            let seed = try r.take(UInt32.self)
            let n = Int(try r.take(UInt32.self))
            guard n <= r.left / 18 else { throw Damaged() }
            var nodes = [Node](repeating: .zero, count: n)
            for i in 0 ..< n { nodes[i].x = Float(bitPattern: try r.take(UInt32.self)) }
            for i in 0 ..< n { nodes[i].y = Float(bitPattern: try r.take(UInt32.self)) }
            for i in 0 ..< n { nodes[i].force = Float(try r.take(UInt16.self)) / 65535 }
            for i in 0 ..< n { nodes[i].altitude = Float(try r.take(UInt16.self)) / 65535 * .pi / 2 }
            for i in 0 ..< n { nodes[i].azimuth = Float(try r.take(UInt16.self)) / 65535 * 2 * .pi }
            for i in 0 ..< n { nodes[i].time = Float(bitPattern: try r.take(UInt32.self)) }
            guard nodes.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.time.isFinite }) else { throw Damaged() }
            strokes.append(Stroke(id: id, tool: tool, grade: grade, seed: seed, make: make, nodes: nodes))
        }
        return strokes
    }

    private static func share(_ value: Float, _ full: Float) -> UInt16 {
        UInt16((simd_clamp(value / full, 0, 1) * 65535).rounded())
    }

    private struct Reader {
        private let data: Data
        private var at: Int

        init(_ data: Data) {
            self.data = data
            at = data.startIndex
        }

        var left: Int { data.endIndex - at }

        mutating func take<T>(_ type: T.Type) throws -> T {
            let size = MemoryLayout<T>.size
            guard left >= size else { throw Damaged() }
            defer { at += size }
            let from = at - data.startIndex
            return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: from, as: T.self) }
        }
    }
}

private extension Data {
    mutating func put(_ value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

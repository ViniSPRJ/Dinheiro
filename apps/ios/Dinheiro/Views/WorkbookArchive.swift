#if os(macOS)
import Foundation
import zlib

// Single-disk ZIP without encryption, ZIP64, descriptors or filesystem extraction.
enum WorkbookArchive {
    enum Problem: Error { case invalid }
    static func files(_ data: Data) throws -> [String: Data] {
        let bad = Problem.invalid
        guard data.count >= 22, data.count <= 5 * 1024 * 1024 else { throw bad }
        let bytes = [UInt8](data)
        func u16(_ offset: Int) throws -> Int {
            guard offset >= 0, offset + 2 <= bytes.count else { throw bad }
            return Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
        }
        func u32(_ offset: Int) throws -> Int {
            try u16(offset) | (u16(offset + 2) << 16)
        }
        let end = bytes.count - 22
        let count = try u16(end + 10)
        var cursor = try u32(end + 16)
        let directory = cursor
        guard try u32(end) == 0x06054b50, try u32(end + 4) == 0,
              try u16(end + 8) == count, (1...40).contains(count),
              try u16(end + 20) == 0, try u32(end + 12) + directory == end else { throw bad }
        var remaining = 4 * 1024 * 1024
        var files = [String: Data]()
        var ranges = [Range<Int>]()
        for _ in 0..<count {
            try Task.checkCancellation()
            guard try u32(cursor) == 0x02014b50 else { throw bad }
            let flags = try u16(cursor + 8), method = try u16(cursor + 10)
            let checksum = try u32(cursor + 16)
            let compressed = try u32(cursor + 20), size = try u32(cursor + 24)
            let length = try u16(cursor + 28), name = cursor + 46
            let local = try u32(cursor + 42)
            guard flags & ~0x806 == 0, method == 0 || method == 8, try u16(cursor + 34) == 0,
                  size <= remaining, (1...160).contains(length), name + length <= end,
                  let path = String(bytes: bytes[name..<name+length], encoding: .ascii),
                  files[path] == nil, try u32(local) == 0x04034b50,
                  try u16(local + 6) == flags, try u16(local + 8) == method,
                  try u32(local + 14) == checksum, try u32(local + 18) == compressed,
                  try u32(local + 22) == size, try u16(local + 26) == length else { throw bad }
            let start = try local + 30 + length + u16(local + 28)
            let range = local..<(start + compressed)
            guard range.upperBound <= directory, !ranges.contains(where: { $0.overlaps(range) }),
                  bytes[local+30..<local+30+length] == bytes[name..<name+length] else { throw bad }
            ranges.append(range)
            remaining -= size
            let source = Array(bytes[start..<start+compressed])
            let decoded = try method == 0 ? source : inflateRaw(source, size: size)
            guard decoded.count == size,
                  decoded.withUnsafeBufferPointer({ crc32(0, $0.baseAddress, UInt32(size)) }) == checksum else { throw bad }
            files[path] = Data(decoded)
            cursor = try name + length + u16(cursor + 30) + u16(cursor + 32)
        }
        guard cursor == end, ranges.reduce(0, { $0 + $1.count }) == directory else { throw bad }
        return files
    }

    private static func inflateRaw(_ bytes: [UInt8], size: Int) throws -> [UInt8] {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else { throw Problem.invalid }
        defer { inflateEnd(&stream) }
        var output = [UInt8](repeating: 0, count: size + 1)
        let result = bytes.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { destination in
                stream.next_in = UnsafeMutablePointer(mutating: input.baseAddress)
                stream.avail_in = UInt32(input.count)
                stream.next_out = destination.baseAddress
                stream.avail_out = UInt32(destination.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard result == Z_STREAM_END, stream.total_in == bytes.count, stream.total_out == size
        else { throw Problem.invalid }
        output.removeLast()
        return output
    }
}
#endif

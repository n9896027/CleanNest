import Darwin
import Foundation
#if canImport(xlocale) && canImport(stdlib_h)
import stdlib_h
import xlocale
#elseif canImport(xlocale)
import xlocale
#endif
#if DEBUG
import os
#endif

/// Allowlisted fields extracted from a launchd property list without full-dictionary
/// deserialization or materializing `EnvironmentVariables` keys/values.
public struct LaunchdPlistAllowlistedFields: Codable, Equatable, Hashable, Sendable {
    public let label: String?
    public let program: String?
    /// `BundleProgram` (used by `MacDevDoctor` for SMAppService / app-bundle managed agents).
    public let bundleProgram: String?
    public let programArguments: [String]
    /// Total element count in `ProgramArguments`, counted without decoding skipped elements.
    public let programArgumentCount: Int
    public let workingDirectory: String?
    public let standardOutPath: String?
    public let standardErrorPath: String?
    public let runAtLoad: Bool
    public let keepAlive: Bool
    public let startInterval: Int?
    /// Records presence of `StartCalendarInterval` without decoding its contents.
    public let hasStartCalendarInterval: Bool
    public let legacyDisabledKey: Bool?
    /// Records presence of `EnvironmentVariables` without decoding any child key or value.
    public let sawEnvironmentVariablesKey: Bool

    public var hasEnvironmentVariables: Bool { sawEnvironmentVariablesKey }

    public init(
        label: String? = nil,
        program: String? = nil,
        bundleProgram: String? = nil,
        programArguments: [String] = [],
        programArgumentCount: Int = 0,
        workingDirectory: String? = nil,
        standardOutPath: String? = nil,
        standardErrorPath: String? = nil,
        runAtLoad: Bool = false,
        keepAlive: Bool = false,
        startInterval: Int? = nil,
        hasStartCalendarInterval: Bool = false,
        legacyDisabledKey: Bool? = nil,
        sawEnvironmentVariablesKey: Bool = false
    ) {
        self.label = label
        self.program = program
        self.bundleProgram = bundleProgram
        self.programArguments = programArguments
        self.programArgumentCount = programArgumentCount
        self.workingDirectory = workingDirectory
        self.standardOutPath = standardOutPath
        self.standardErrorPath = standardErrorPath
        self.runAtLoad = runAtLoad
        self.keepAlive = keepAlive
        self.startInterval = startInterval
        self.hasStartCalendarInterval = hasStartCalendarInterval
        self.legacyDisabledKey = legacyDisabledKey
        self.sawEnvironmentVariablesKey = sawEnvironmentVariablesKey
    }
}

/// Fail-closed error reasons returned by `LaunchdPlistAllowlistReader`.
public enum LaunchdPlistReadFailure: String, Error, Codable, Hashable, Sendable {
    case notRegularFile
    case emptyOrOversized
    case unreadable
    case unsupportedEncoding
    case malformed
    case depthExceeded
}

/// Byte-level, zero-fallback allowlist reader for launchd `.plist` files.
///
/// Supports UTF-8 XML plists and `bplist00` binary plists directly over a manually
/// allocated raw buffer that is cleared with `memset_s` before deallocation.
/// Never calls `PropertyListSerialization`, `XMLParser`, or `Data(contentsOf:)`.
public enum LaunchdPlistAllowlistReader {
    public static let defaultMaximumFileBytes: Int64 = 524_288
    private static let maximumNestingDepth = 8

    public enum ArgumentPolicy: Equatable, Sendable {
        /// Decodes `argv[0]`; decodes `argv[1]` only when it starts with `"/"` or `"~/"`;
        /// skips `argv[2...]` without decoding while still counting `programArgumentCount`.
        case executableAndScriptPath
        /// Decodes up to `maximumCount` string elements, each bounded to `maximumBytesEach` UTF-8 bytes.
        /// Never decodes `EnvironmentVariables`.
        case all(maximumCount: Int, maximumBytesEach: Int)
    }

    #if DEBUG
    private static let materializationObserverLock = OSAllocatedUnfairLock<(@Sendable (String) -> Void)?>(
        initialState: nil
    )

    internal static var materializationObserver: (@Sendable (String) -> Void)? {
        get { materializationObserverLock.withLock { $0 } }
        set { materializationObserverLock.withLock { $0 = newValue } }
    }
    #endif

    @inline(__always)
    private static func recordMaterializedString(_ string: String) -> String {
        #if DEBUG
        if let observer = materializationObserverLock.withLock({ $0 }) {
            observer(string)
        }
        #endif
        return string
    }

    /// Reads and parses a launchd `.plist` file at `url` using a bounded POSIX raw buffer.
    public static func read(
        at url: URL,
        maximumFileBytes: Int64 = defaultMaximumFileBytes,
        argumentPolicy: ArgumentPolicy
    ) -> Result<LaunchdPlistAllowlistedFields, LaunchdPlistReadFailure> {
        let effectiveMax = min(maximumFileBytes, defaultMaximumFileBytes)
        guard effectiveMax > 0 else {
            return .failure(.emptyOrOversized)
        }

        let path = url.standardizedFileURL.path
        let fd = path.withCString { cPath in
            Darwin.open(cPath, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        }
        if fd < 0 {
            let err = errno
            if err == ELOOP || err == EISDIR {
                return .failure(.notRegularFile)
            }
            return .failure(.unreadable)
        }
        defer { Darwin.close(fd) }

        var st = stat()
        guard Darwin.fstat(fd, &st) == 0 else {
            return .failure(.unreadable)
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            return .failure(.notRegularFile)
        }

        let fileSize = Int64(st.st_size)
        guard fileSize > 0, fileSize <= effectiveMax else {
            return .failure(.emptyOrOversized)
        }
        let byteCount = Int(fileSize)

        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: byteCount, alignment: 1)
        defer {
            if let base = buffer.baseAddress, buffer.count > 0 {
                _ = Darwin.memset_s(base, buffer.count, 0, buffer.count)
            }
            buffer.deallocate()
        }

        guard let baseAddress = buffer.baseAddress else {
            return .failure(.unreadable)
        }

        var totalRead = 0
        while totalRead < byteCount {
            let n = Darwin.read(fd, baseAddress.advanced(by: totalRead), byteCount - totalRead)
            if n > 0 {
                totalRead += n
            } else if n == 0 {
                break
            } else {
                if errno == EINTR { continue }
                return .failure(.unreadable)
            }
        }

        guard totalRead > 0 else {
            return .failure(.emptyOrOversized)
        }

        // Fail closed if the file grew past `effectiveMax` while reading.
        if totalRead == Int(effectiveMax) {
            var extraByte: UInt8 = 0
            defer {
                withUnsafeMutableBytes(of: &extraByte) { raw in
                    if let base = raw.baseAddress, raw.count > 0 {
                        _ = Darwin.memset_s(base, raw.count, 0, raw.count)
                    }
                }
            }
            while true {
                let extraRead = withUnsafeMutableBytes(of: &extraByte) { raw -> ssize_t in
                    guard let base = raw.baseAddress else { return -1 }
                    return Darwin.read(fd, base, 1)
                }
                if extraRead > 0 {
                    return .failure(.emptyOrOversized)
                } else if extraRead == 0 {
                    break
                } else {
                    if errno == EINTR { continue }
                    return .failure(.unreadable)
                }
            }
        }

        let rawSlice = UnsafeRawBufferPointer(rebasing: buffer[0..<totalRead])
        return parse(bytes: rawSlice, argumentPolicy: argumentPolicy)
    }

    internal static func parse(
        bytes: UnsafeRawBufferPointer,
        argumentPolicy: ArgumentPolicy
    ) -> Result<LaunchdPlistAllowlistedFields, LaunchdPlistReadFailure> {
        guard bytes.count > 0 else {
            return .failure(.emptyOrOversized)
        }

        // 1. Binary plist magic: "bplist00"
        if matchesPrefix(bytes, at: 0, ascii: KeyBytes.bplist00Magic) {
            var parser = BinaryPlistParser(bytes: bytes, argumentPolicy: argumentPolicy)
            return parser.parse()
        }

        // 2. Reject UTF-16 / UTF-32 BOMs and null-interleaved UTF-16 XML explicitly.
        if isUnsupportedUTF16Or32(bytes) {
            return .failure(.unsupportedEncoding)
        }

        // 3. Optional UTF-8 BOM.
        var xmlStart = 0
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            xmlStart = 3
        }

        // Skip leading ASCII whitespace.
        while xmlStart < bytes.count, isASCIIWhitespace(bytes[xmlStart]) {
            xmlStart += 1
        }
        guard xmlStart < bytes.count else {
            return .failure(.unsupportedEncoding)
        }

        // 4. XML plist magic: <?xml, <!DOCTYPE, or <plist
        let isXML = matchesPrefix(bytes, at: xmlStart, ascii: KeyBytes.xmlDeclLower)
            || matchesPrefix(bytes, at: xmlStart, ascii: KeyBytes.xmlDeclUpper)
            || matchesPrefix(bytes, at: xmlStart, ascii: KeyBytes.doctypePrefix)
            || matchesPrefix(bytes, at: xmlStart, ascii: KeyBytes.plistOpenPrefix)

        guard isXML else {
            return .failure(.unsupportedEncoding)
        }

        var xmlParser = XMLPlistParser(bytes: bytes, startIndex: xmlStart, argumentPolicy: argumentPolicy)
        return xmlParser.parse()
    }

    // MARK: - Shared Allowlist Key Matching (Zero String Materialization)

    private enum AllowlistedKey {
        case label
        case program
        case bundleProgram
        case programArguments
        case workingDirectory
        case standardOutPath
        case standardErrorPath
        case runAtLoad
        case keepAlive
        case startInterval
        case startCalendarInterval
        case disabled
        case environmentVariables
        case other
    }

    private enum KeyBytes {
        static let bplist00Magic: [UInt8] = Array("bplist00".utf8)
        static let xmlDeclLower: [UInt8] = Array("<?xml".utf8)
        static let xmlDeclUpper: [UInt8] = Array("<?XML".utf8)
        static let doctypePrefix: [UInt8] = Array("<!DOCTYPE".utf8)
        static let plistOpenPrefix: [UInt8] = Array("<plist".utf8)

        static let label: [UInt8] = Array("Label".utf8)
        static let program: [UInt8] = Array("Program".utf8)
        static let bundleProgram: [UInt8] = Array("BundleProgram".utf8)
        static let programArguments: [UInt8] = Array("ProgramArguments".utf8)
        static let workingDirectory: [UInt8] = Array("WorkingDirectory".utf8)
        static let standardOutPath: [UInt8] = Array("StandardOutPath".utf8)
        static let standardErrorPath: [UInt8] = Array("StandardErrorPath".utf8)
        static let runAtLoad: [UInt8] = Array("RunAtLoad".utf8)
        static let keepAlive: [UInt8] = Array("KeepAlive".utf8)
        static let startInterval: [UInt8] = Array("StartInterval".utf8)
        static let startCalendarInterval: [UInt8] = Array("StartCalendarInterval".utf8)
        static let disabled: [UInt8] = Array("Disabled".utf8)
        static let environmentVariables: [UInt8] = Array("EnvironmentVariables".utf8)
    }

    private static func matchAllowlistedKey(utf8Bytes: UnsafeRawBufferPointer, range: Range<Int>) -> AllowlistedKey {
        let len = range.count
        switch len {
        case 5:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.label) { return .label }
        case 7:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.program) { return .program }
        case 8:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.disabled) { return .disabled }
        case 9:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.runAtLoad) { return .runAtLoad }
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.keepAlive) { return .keepAlive }
        case 13:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.bundleProgram) { return .bundleProgram }
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.startInterval) { return .startInterval }
        case 15:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.standardOutPath) { return .standardOutPath }
        case 16:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.programArguments) { return .programArguments }
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.workingDirectory) { return .workingDirectory }
        case 17:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.standardErrorPath) { return .standardErrorPath }
        case 20:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.environmentVariables) { return .environmentVariables }
        case 21:
            if equalsASCII(utf8Bytes, range: range, ascii: KeyBytes.startCalendarInterval) { return .startCalendarInterval }
        default:
            break
        }
        return .other
    }

    private static func matchAllowlistedKey(array: [UInt8]) -> AllowlistedKey {
        switch array.count {
        case 5:
            if array == KeyBytes.label { return .label }
        case 7:
            if array == KeyBytes.program { return .program }
        case 8:
            if array == KeyBytes.disabled { return .disabled }
        case 9:
            if array == KeyBytes.runAtLoad { return .runAtLoad }
            if array == KeyBytes.keepAlive { return .keepAlive }
        case 13:
            if array == KeyBytes.bundleProgram { return .bundleProgram }
            if array == KeyBytes.startInterval { return .startInterval }
        case 15:
            if array == KeyBytes.standardOutPath { return .standardOutPath }
        case 16:
            if array == KeyBytes.programArguments { return .programArguments }
            if array == KeyBytes.workingDirectory { return .workingDirectory }
        case 17:
            if array == KeyBytes.standardErrorPath { return .standardErrorPath }
        case 20:
            if array == KeyBytes.environmentVariables { return .environmentVariables }
        case 21:
            if array == KeyBytes.startCalendarInterval { return .startCalendarInterval }
        default:
            break
        }
        return .other
    }

    private static func matchAllowlistedKeyUTF16BE(
        bytes: UnsafeRawBufferPointer,
        dataOffset: Int,
        unitCount: Int
    ) -> AllowlistedKey {
        let candidate: [UInt8]?
        switch unitCount {
        case 5: candidate = KeyBytes.label
        case 7: candidate = KeyBytes.program
        case 8: candidate = KeyBytes.disabled
        case 9:
            if equalsUTF16BE(bytes, dataOffset: dataOffset, ascii: KeyBytes.runAtLoad) { return .runAtLoad }
            if equalsUTF16BE(bytes, dataOffset: dataOffset, ascii: KeyBytes.keepAlive) { return .keepAlive }
            return .other
        case 13:
            if equalsUTF16BE(bytes, dataOffset: dataOffset, ascii: KeyBytes.bundleProgram) { return .bundleProgram }
            if equalsUTF16BE(bytes, dataOffset: dataOffset, ascii: KeyBytes.startInterval) { return .startInterval }
            return .other
        case 15: candidate = KeyBytes.standardOutPath
        case 16:
            if equalsUTF16BE(bytes, dataOffset: dataOffset, ascii: KeyBytes.programArguments) { return .programArguments }
            if equalsUTF16BE(bytes, dataOffset: dataOffset, ascii: KeyBytes.workingDirectory) { return .workingDirectory }
            return .other
        case 17: candidate = KeyBytes.standardErrorPath
        case 20: candidate = KeyBytes.environmentVariables
        case 21: candidate = KeyBytes.startCalendarInterval
        default: candidate = nil
        }

        guard let expected = candidate,
              equalsUTF16BE(bytes, dataOffset: dataOffset, ascii: expected) else {
            return .other
        }
        switch unitCount {
        case 5: return .label
        case 7: return .program
        case 8: return .disabled
        case 15: return .standardOutPath
        case 17: return .standardErrorPath
        case 20: return .environmentVariables
        case 21: return .startCalendarInterval
        default: return .other
        }
    }

    // MARK: - Byte Helpers

    @inline(__always)
    private static func isASCIIWhitespace(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D
    }

    private static func matchesPrefix(_ bytes: UnsafeRawBufferPointer, at offset: Int, ascii: [UInt8]) -> Bool {
        guard offset >= 0, offset + ascii.count <= bytes.count else { return false }
        for i in 0..<ascii.count {
            if bytes[offset + i] != ascii[i] { return false }
        }
        return true
    }

    private static func equalsASCII(_ bytes: UnsafeRawBufferPointer, range: Range<Int>, ascii: [UInt8]) -> Bool {
        guard range.count == ascii.count else { return false }
        for i in 0..<ascii.count {
            if bytes[range.lowerBound + i] != ascii[i] { return false }
        }
        return true
    }

    private static func equalsUTF16BE(_ bytes: UnsafeRawBufferPointer, dataOffset: Int, ascii: [UInt8]) -> Bool {
        for i in 0..<ascii.count {
            let pos = dataOffset + i * 2
            if bytes[pos] != 0 || bytes[pos + 1] != ascii[i] {
                return false
            }
        }
        return true
    }

    private static func isUnsupportedUTF16Or32(_ bytes: UnsafeRawBufferPointer) -> Bool {
        if bytes.count >= 2 {
            // UTF-16 BE BOM (FE FF) or UTF-16 LE / UTF-32 LE BOM (FF FE)
            if (bytes[0] == 0xFE && bytes[1] == 0xFF) || (bytes[0] == 0xFF && bytes[1] == 0xFE) {
                return true
            }
        }
        if bytes.count >= 4 {
            // UTF-32 BE BOM (00 00 FE FF)
            if bytes[0] == 0x00 && bytes[1] == 0x00 && bytes[2] == 0xFE && bytes[3] == 0xFF {
                return true
            }
            // Null-interleaved UTF-16BE XML (`<`, `?` / `!` / `p`)
            if bytes[0] == 0x00 && bytes[1] == 0x3C && bytes[2] == 0x00
                && (bytes[3] == 0x3F || bytes[3] == 0x21 || bytes[3] == 0x70) {
                return true
            }
            // Null-interleaved UTF-16LE XML (`<`, `?` / `!` / `p`)
            if bytes[0] == 0x3C && bytes[1] == 0x00
                && (bytes[2] == 0x3F || bytes[2] == 0x21 || bytes[2] == 0x70)
                && bytes[3] == 0x00 {
                return true
            }
        }
        return false
    }

    private static func zeroByteArray(_ array: inout [UInt8]) {
        guard !array.isEmpty else { return }
        array.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress, raw.count > 0 {
                _ = Darwin.memset_s(base, raw.count, 0, raw.count)
            }
        }
    }

    private static func zeroUInt16Array(_ array: inout [UInt16]) {
        guard !array.isEmpty else { return }
        array.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress, raw.count > 0 {
                _ = Darwin.memset_s(base, raw.count, 0, raw.count)
            }
        }
    }

    private static func hasPathPrefix(_ bytes: [UInt8]) -> Bool {
        if bytes.first == 0x2F { return true } // "/"
        if bytes.count >= 2, bytes[0] == 0x7E, bytes[1] == 0x2F { return true } // "~/"
        return false
    }

    private enum DecodedStringOutcome {
        case decoded(String)
        case wrongType
        case exceedsByteLimit
        case malformedEncoding
    }

    // MARK: - Mutable Accumulator

    private struct FieldBuilder {
        var label: String?
        var program: String?
        var bundleProgram: String?
        var programArguments: [String] = []
        var programArgumentCount: Int = 0
        var workingDirectory: String?
        var standardOutPath: String?
        var standardErrorPath: String?
        var runAtLoad: Bool = false
        var keepAlive: Bool = false
        var startInterval: Int?
        var hasStartCalendarInterval: Bool = false
        var legacyDisabledKey: Bool?
        var sawEnvironmentVariablesKey: Bool = false

        func build() -> LaunchdPlistAllowlistedFields {
            LaunchdPlistAllowlistedFields(
                label: label,
                program: program,
                bundleProgram: bundleProgram,
                programArguments: programArguments,
                programArgumentCount: programArgumentCount,
                workingDirectory: workingDirectory,
                standardOutPath: standardOutPath,
                standardErrorPath: standardErrorPath,
                runAtLoad: runAtLoad,
                keepAlive: keepAlive,
                startInterval: startInterval,
                hasStartCalendarInterval: hasStartCalendarInterval,
                legacyDisabledKey: legacyDisabledKey,
                sawEnvironmentVariablesKey: sawEnvironmentVariablesKey
            )
        }
    }

    // MARK: - Handwritten Byte-Level UTF-8 XML Tokenizer

    private struct XMLPlistParser {
        let bytes: UnsafeRawBufferPointer
        var pos: Int
        let argumentPolicy: ArgumentPolicy

        private static let tagDict: [UInt8] = Array("dict".utf8)
        private static let tagArray: [UInt8] = Array("array".utf8)
        private static let tagKey: [UInt8] = Array("key".utf8)
        private static let tagString: [UInt8] = Array("string".utf8)
        private static let tagInteger: [UInt8] = Array("integer".utf8)
        private static let tagReal: [UInt8] = Array("real".utf8)
        private static let tagTrue: [UInt8] = Array("true".utf8)
        private static let tagFalse: [UInt8] = Array("false".utf8)
        private static let tagDate: [UInt8] = Array("date".utf8)
        private static let tagData: [UInt8] = Array("data".utf8)
        private static let tagPlist: [UInt8] = Array("plist".utf8)
        private static let cdataPrefix: [UInt8] = Array("<![CDATA[".utf8)
        private static let commentOpen: [UInt8] = Array("<!--".utf8)
        private static let commentClose: [UInt8] = Array("-->".utf8)

        init(bytes: UnsafeRawBufferPointer, startIndex: Int, argumentPolicy: ArgumentPolicy) {
            self.bytes = bytes
            self.pos = startIndex
            self.argumentPolicy = argumentPolicy
        }

        mutating func parse() -> Result<LaunchdPlistAllowlistedFields, LaunchdPlistReadFailure> {
            // 1. Prolog: optional <?xml ...?>, comments, optional <!DOCTYPE ...>
            while pos < bytes.count {
                skipWhitespace()
                guard pos < bytes.count else { return .failure(.malformed) }
                if matches(Self.cdataPrefix) {
                    return .failure(.malformed)
                }
                if matches(Self.commentOpen) {
                    guard skipComment() else { return .failure(.malformed) }
                    continue
                }
                if pos + 1 < bytes.count, bytes[pos] == 0x3C, bytes[pos + 1] == 0x3F {
                    // Processing instruction <? ... ?>
                    if let failure = parseProcessingInstruction() {
                        return .failure(failure)
                    }
                    continue
                }
                if matches(KeyBytes.doctypePrefix) {
                    guard skipDoctype() else { return .failure(.malformed) }
                    continue
                }
                break
            }

            // 2. Expect <plist ...>
            guard let plistTag = readOpenTag(),
                  equalsASCII(bytes, range: plistTag.nameRange, ascii: Self.tagPlist),
                  !plistTag.isSelfClosing else {
                return .failure(.malformed)
            }

            // 3. Skip whitespace/comments, expect top-level <dict> or <dict/>
            if let failure = skipTrivia() { return .failure(failure) }
            guard let rootTag = readOpenTag(),
                  equalsASCII(bytes, range: rootTag.nameRange, ascii: Self.tagDict) else {
                return .failure(.malformed)
            }

            var builder = FieldBuilder()
            if !rootTag.isSelfClosing {
                if let failure = parseTopLevelDict(into: &builder) {
                    return .failure(failure)
                }
            }

            // 4. Expect </plist> and only trailing trivia afterwards.
            if let failure = skipTrivia() { return .failure(failure) }
            guard consumeCloseTag(expected: Self.tagPlist) else {
                return .failure(.malformed)
            }
            if let failure = skipTrivia() { return .failure(failure) }
            guard pos == bytes.count else {
                return .failure(.malformed)
            }

            return .success(builder.build())
        }

        private mutating func parseTopLevelDict(into builder: inout FieldBuilder) -> LaunchdPlistReadFailure? {
            while true {
                if let failure = skipTrivia() { return failure }
                guard pos < bytes.count else { return .malformed }
                if consumeCloseTag(expected: Self.tagDict) {
                    return nil
                }

                // Read <key>...</key> or <key/>
                guard let keyTag = readOpenTag(),
                      equalsASCII(bytes, range: keyTag.nameRange, ascii: Self.tagKey) else {
                    return .malformed
                }

                let matchedKey: AllowlistedKey
                if keyTag.isSelfClosing {
                    matchedKey = .other
                } else {
                    guard let contentRange = scanTextUntilCloseTag(expected: Self.tagKey) else {
                        return .malformed
                    }
                    switch classifyXMLKey(range: contentRange) {
                    case .success(let key):
                        matchedKey = key
                    case .failure(let failure):
                        return failure
                    }
                }

                if let failure = skipTrivia() { return failure }
                guard pos < bytes.count else { return .malformed }

                switch matchedKey {
                case .label:
                    if let failure = parseOptionalStringField(into: &builder.label) { return failure }
                case .program:
                    if let failure = parseOptionalStringField(into: &builder.program) { return failure }
                case .bundleProgram:
                    if let failure = parseOptionalStringField(into: &builder.bundleProgram) { return failure }
                case .workingDirectory:
                    if let failure = parseOptionalStringField(into: &builder.workingDirectory) { return failure }
                case .standardOutPath:
                    if let failure = parseOptionalStringField(into: &builder.standardOutPath) { return failure }
                case .standardErrorPath:
                    if let failure = parseOptionalStringField(into: &builder.standardErrorPath) { return failure }
                case .runAtLoad:
                    if let failure = parseBoolLikeField(into: &builder.runAtLoad) { return failure }
                case .keepAlive:
                    if let failure = parseKeepAliveField(into: &builder.keepAlive) { return failure }
                case .startInterval:
                    if let failure = parseOptionalIntField(into: &builder.startInterval) { return failure }
                case .startCalendarInterval:
                    builder.hasStartCalendarInterval = true
                    if let failure = skipValue(depth: 1) { return failure }
                case .disabled:
                    if let failure = parseStrictBoolField(into: &builder.legacyDisabledKey) { return failure }
                case .programArguments:
                    if let failure = parseProgramArgumentsField(into: &builder) { return failure }
                case .environmentVariables:
                    builder.sawEnvironmentVariablesKey = true
                    if let failure = skipValue(depth: 1) { return failure }
                case .other:
                    if let failure = skipValue(depth: 1) { return failure }
                }
            }
        }

        private mutating func parseOptionalStringField(into target: inout String?) -> LaunchdPlistReadFailure? {
            let saved = pos
            guard let tag = readOpenTag() else { return .malformed }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagString) {
                if tag.isSelfClosing {
                    target = recordMaterializedString("")
                    return nil
                }
                guard let contentRange = scanTextUntilCloseTag(expected: Self.tagString) else {
                    return .malformed
                }
                switch decodeXMLString(range: contentRange, maxBytes: nil) {
                case .decoded(let value):
                    target = value
                    return nil
                case .malformedEncoding:
                    return .malformed
                case .wrongType, .exceedsByteLimit:
                    target = nil
                    return nil
                }
            }
            // Last-write-wins dictionary semantics: mismatched later type resets field.
            target = nil
            pos = saved
            return skipValue(depth: 1)
        }

        private mutating func parseStrictBoolField(into target: inout Bool?) -> LaunchdPlistReadFailure? {
            let saved = pos
            guard let tag = readOpenTag() else { return .malformed }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagTrue) {
                if !tag.isSelfClosing, !consumeEmptyCloseTag(expected: Self.tagTrue) {
                    return .malformed
                }
                target = true
                return nil
            }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagFalse) {
                if !tag.isSelfClosing, !consumeEmptyCloseTag(expected: Self.tagFalse) {
                    return .malformed
                }
                target = false
                return nil
            }
            target = nil
            pos = saved
            return skipValue(depth: 1)
        }

        private mutating func parseBoolLikeField(into target: inout Bool) -> LaunchdPlistReadFailure? {
            let saved = pos
            guard let tag = readOpenTag() else { return .malformed }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagTrue) {
                if !tag.isSelfClosing, !consumeEmptyCloseTag(expected: Self.tagTrue) {
                    return .malformed
                }
                target = true
                return nil
            }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagFalse) {
                if !tag.isSelfClosing, !consumeEmptyCloseTag(expected: Self.tagFalse) {
                    return .malformed
                }
                target = false
                return nil
            }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagInteger) {
                if tag.isSelfClosing { return .malformed }
                guard let contentRange = scanTextUntilCloseTag(expected: Self.tagInteger),
                      let value = parseInt64(range: contentRange) else {
                    return .malformed
                }
                target = value != 0
                return nil
            }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagReal) {
                if tag.isSelfClosing { return .malformed }
                guard let contentRange = scanTextUntilCloseTag(expected: Self.tagReal),
                      let value = parseDouble(range: contentRange) else {
                    return .malformed
                }
                target = value != 0
                return nil
            }
            target = false
            pos = saved
            return skipValue(depth: 1)
        }

        private mutating func parseKeepAliveField(into target: inout Bool) -> LaunchdPlistReadFailure? {
            let saved = pos
            guard let tag = readOpenTag() else { return .malformed }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagDict) {
                if tag.isSelfClosing {
                    target = false
                    return nil
                }
                let nextDepth = 2
                guard nextDepth <= maximumNestingDepth else { return .depthExceeded }
                switch skipDictBody(depth: nextDepth) {
                case .success(let entryCount):
                    target = entryCount > 0
                    return nil
                case .failure(let failure):
                    return failure
                }
            }
            pos = saved
            return parseBoolLikeField(into: &target)
        }

        private mutating func parseOptionalIntField(into target: inout Int?) -> LaunchdPlistReadFailure? {
            let saved = pos
            guard let tag = readOpenTag() else { return .malformed }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagInteger) {
                if tag.isSelfClosing { return .malformed }
                guard let contentRange = scanTextUntilCloseTag(expected: Self.tagInteger),
                      let value = parseInt64(range: contentRange) else {
                    return .malformed
                }
                target = Int(exactly: value)
                return nil
            }
            target = nil
            pos = saved
            return skipValue(depth: 1)
        }

        private mutating func parseProgramArgumentsField(into builder: inout FieldBuilder) -> LaunchdPlistReadFailure? {
            let saved = pos
            guard let tag = readOpenTag() else { return .malformed }
            guard equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagArray) else {
                builder.programArguments = []
                builder.programArgumentCount = 0
                pos = saved
                return skipValue(depth: 1)
            }
            builder.programArguments = []
            builder.programArgumentCount = 0
            if tag.isSelfClosing {
                return nil
            }

            let arrayDepth = 2
            guard arrayDepth <= maximumNestingDepth else { return .depthExceeded }

            var index = 0
            var decodedArg0 = false
            var invalidatedAllPolicy = false
            while true {
                if let failure = skipTrivia() { return failure }
                guard pos < bytes.count else { return .malformed }
                if consumeCloseTag(expected: Self.tagArray) {
                    return nil
                }

                let elementStart = pos

                switch argumentPolicy {
                case .executableAndScriptPath:
                    if index == 0 {
                        if let elemTag = readOpenTag(),
                           equalsASCII(bytes, range: elemTag.nameRange, ascii: Self.tagString) {
                            if elemTag.isSelfClosing {
                                builder.programArguments.append(recordMaterializedString(""))
                                decodedArg0 = true
                            } else {
                                guard let contentRange = scanTextUntilCloseTag(expected: Self.tagString) else {
                                    return .malformed
                                }
                                switch decodeXMLString(range: contentRange, maxBytes: nil) {
                                case .decoded(let arg0):
                                    builder.programArguments.append(arg0)
                                    decodedArg0 = true
                                case .malformedEncoding:
                                    return .malformed
                                case .wrongType, .exceedsByteLimit:
                                    decodedArg0 = false
                                }
                            }
                        } else {
                            pos = elementStart
                            if let failure = skipValue(depth: arrayDepth) {
                                return failure
                            }
                        }
                    } else if index == 1, decodedArg0 {
                        if let elemTag = readOpenTag(),
                           equalsASCII(bytes, range: elemTag.nameRange, ascii: Self.tagString) {
                            if !elemTag.isSelfClosing {
                                guard let contentRange = scanTextUntilCloseTag(expected: Self.tagString) else {
                                    return .malformed
                                }
                                switch decodeXMLStringIfPathPrefixed(range: contentRange) {
                                case .success(let maybePath):
                                    if let path = maybePath {
                                        builder.programArguments.append(path)
                                    }
                                case .failure(let failure):
                                    return failure
                                }
                            }
                        } else {
                            pos = elementStart
                            if let failure = skipValue(depth: arrayDepth) {
                                return failure
                            }
                        }
                    } else {
                        // Never decode argv[1] when argv[0] was missing/non-string, and never decode argv[2...].
                        pos = elementStart
                        if let failure = skipValue(depth: arrayDepth) {
                            return failure
                        }
                    }

                case .all(let maximumCount, let maximumBytesEach):
                    let cappedBytes = max(0, maximumBytesEach)
                    if !invalidatedAllPolicy && index < maximumCount {
                        if let elemTag = readOpenTag(),
                           equalsASCII(bytes, range: elemTag.nameRange, ascii: Self.tagString) {
                            if elemTag.isSelfClosing {
                                builder.programArguments.append(recordMaterializedString(""))
                            } else {
                                guard let contentRange = scanTextUntilCloseTag(expected: Self.tagString) else {
                                    return .malformed
                                }
                                switch decodeXMLString(range: contentRange, maxBytes: cappedBytes) {
                                case .decoded(let arg):
                                    builder.programArguments.append(arg)
                                case .exceedsByteLimit, .wrongType:
                                    builder.programArguments = []
                                    invalidatedAllPolicy = true
                                case .malformedEncoding:
                                    return .malformed
                                }
                            }
                        } else {
                            // Non-string element invalidates `[String]` semantics: clear and stop decoding.
                            builder.programArguments = []
                            invalidatedAllPolicy = true
                            pos = elementStart
                            if let failure = skipValue(depth: arrayDepth) {
                                return failure
                            }
                        }
                    } else {
                        pos = elementStart
                        if let failure = skipValue(depth: arrayDepth) {
                            return failure
                        }
                    }
                }

                index += 1
                builder.programArgumentCount = index
            }
        }

        // MARK: - Structural Skip (Zero Decoding)

        private mutating func skipValue(depth: Int) -> LaunchdPlistReadFailure? {
            if let failure = skipTrivia() { return failure }
            guard let tag = readOpenTag() else { return .malformed }

            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagTrue) {
                if !tag.isSelfClosing, !consumeEmptyCloseTag(expected: Self.tagTrue) {
                    return .malformed
                }
                return nil
            }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagFalse) {
                if !tag.isSelfClosing, !consumeEmptyCloseTag(expected: Self.tagFalse) {
                    return .malformed
                }
                return nil
            }

            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagString) {
                if tag.isSelfClosing { return nil }
                return scanTextUntilCloseTag(expected: Self.tagString) == nil ? .malformed : nil
            }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagInteger) {
                if tag.isSelfClosing { return nil }
                return scanTextUntilCloseTag(expected: Self.tagInteger) == nil ? .malformed : nil
            }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagReal) {
                if tag.isSelfClosing { return nil }
                return scanTextUntilCloseTag(expected: Self.tagReal) == nil ? .malformed : nil
            }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagDate) {
                if tag.isSelfClosing { return nil }
                return scanTextUntilCloseTag(expected: Self.tagDate) == nil ? .malformed : nil
            }
            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagData) {
                if tag.isSelfClosing { return nil }
                return scanTextUntilCloseTag(expected: Self.tagData) == nil ? .malformed : nil
            }

            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagArray) {
                let nextDepth = depth + 1
                guard nextDepth <= maximumNestingDepth else { return .depthExceeded }
                if tag.isSelfClosing { return nil }
                while true {
                    if let failure = skipTrivia() { return failure }
                    guard pos < bytes.count else { return .malformed }
                    if consumeCloseTag(expected: Self.tagArray) {
                        return nil
                    }
                    if let failure = skipValue(depth: nextDepth) {
                        return failure
                    }
                }
            }

            if equalsASCII(bytes, range: tag.nameRange, ascii: Self.tagDict) {
                let nextDepth = depth + 1
                guard nextDepth <= maximumNestingDepth else { return .depthExceeded }
                if tag.isSelfClosing { return nil }
                switch skipDictBody(depth: nextDepth) {
                case .success:
                    return nil
                case .failure(let failure):
                    return failure
                }
            }

            return .malformed
        }

        private mutating func skipDictBody(depth: Int) -> Result<Int, LaunchdPlistReadFailure> {
            var entryCount = 0
            while true {
                if let failure = skipTrivia() { return .failure(failure) }
                guard pos < bytes.count else { return .failure(.malformed) }
                if consumeCloseTag(expected: Self.tagDict) {
                    return .success(entryCount)
                }
                guard let keyTag = readOpenTag(),
                      equalsASCII(bytes, range: keyTag.nameRange, ascii: Self.tagKey) else {
                    return .failure(.malformed)
                }
                if !keyTag.isSelfClosing {
                    guard scanTextUntilCloseTag(expected: Self.tagKey) != nil else {
                        return .failure(.malformed)
                    }
                }
                if let failure = skipValue(depth: depth) {
                    return .failure(failure)
                }
                entryCount += 1
            }
        }

        // MARK: - XML Low-Level Scanning

        private struct OpenTag {
            let nameRange: Range<Int>
            let isSelfClosing: Bool
        }

        private mutating func skipWhitespace() {
            while pos < bytes.count, isASCIIWhitespace(bytes[pos]) {
                pos += 1
            }
        }

        private mutating func skipTrivia() -> LaunchdPlistReadFailure? {
            while pos < bytes.count {
                skipWhitespace()
                guard pos < bytes.count else { return nil }
                if matches(Self.cdataPrefix) {
                    return .malformed
                }
                if matches(Self.commentOpen) {
                    guard skipComment() else { return .malformed }
                    continue
                }
                break
            }
            return nil
        }

        private mutating func skipComment() -> Bool {
            pos += 4 // "<!--"
            while pos + 2 < bytes.count {
                if bytes[pos] == 0x2D && bytes[pos + 1] == 0x2D && bytes[pos + 2] == 0x3E {
                    pos += 3
                    return true
                }
                pos += 1
            }
            return false
        }

        private mutating func parseProcessingInstruction() -> LaunchdPlistReadFailure? {
            let piStart = pos
            let isXMLDecl = matches(KeyBytes.xmlDeclLower) || matches(KeyBytes.xmlDeclUpper)
            pos += 2 // "<?"
            while pos + 1 < bytes.count {
                if bytes[pos] == 0x3F && bytes[pos + 1] == 0x3E {
                    let bodyRange = (piStart + 2)..<pos
                    pos += 2
                    if isXMLDecl {
                        return validateXMLDeclarationEncoding(range: bodyRange)
                    }
                    return nil
                }
                pos += 1
            }
            return .malformed
        }

        private func validateXMLDeclarationEncoding(range: Range<Int>) -> LaunchdPlistReadFailure? {
            // Search for `encoding` attribute inside <?xml ... ?> without creating a String.
            let encodingNeedle: [UInt8] = Array("encoding".utf8)
            var i = range.lowerBound
            while i + encodingNeedle.count < range.upperBound {
                var matched = true
                for j in 0..<encodingNeedle.count {
                    let b = bytes[i + j]
                    let lower = (b >= 0x41 && b <= 0x5A) ? (b + 32) : b
                    if lower != encodingNeedle[j] {
                        matched = false
                        break
                    }
                }
                if matched {
                    // Ensure token boundary before `encoding`
                    let prevOK = (i == range.lowerBound) || isASCIIWhitespace(bytes[i - 1])
                    var k = i + encodingNeedle.count
                    while k < range.upperBound, isASCIIWhitespace(bytes[k]) { k += 1 }
                    if prevOK, k < range.upperBound, bytes[k] == 0x3D { // '='
                        k += 1
                        while k < range.upperBound, isASCIIWhitespace(bytes[k]) { k += 1 }
                        guard k < range.upperBound,
                              bytes[k] == 0x22 || bytes[k] == 0x27 else {
                            return .malformed
                        }
                        let quote = bytes[k]
                        k += 1
                        let valStart = k
                        while k < range.upperBound, bytes[k] != quote { k += 1 }
                        guard k < range.upperBound else { return .malformed }
                        let valRange = valStart..<k
                        if !isAllowedUTF8EncodingName(range: valRange) {
                            return .unsupportedEncoding
                        }
                        return nil
                    }
                }
                i += 1
            }
            return nil
        }

        private func isAllowedUTF8EncodingName(range: Range<Int>) -> Bool {
            // Accept UTF-8, UTF8, US-ASCII, ASCII (case-insensitive)
            let allowed: [[UInt8]] = [
                Array("utf-8".utf8),
                Array("utf8".utf8),
                Array("us-ascii".utf8),
                Array("ascii".utf8)
            ]
            for name in allowed {
                if range.count == name.count {
                    var ok = true
                    for i in 0..<name.count {
                        let b = bytes[range.lowerBound + i]
                        let lower = (b >= 0x41 && b <= 0x5A) ? (b + 32) : b
                        if lower != name[i] {
                            ok = false
                            break
                        }
                    }
                    if ok { return true }
                }
            }
            return false
        }

        private mutating func skipDoctype() -> Bool {
            pos += KeyBytes.doctypePrefix.count
            var inQuote: UInt8?
            while pos < bytes.count {
                let b = bytes[pos]
                if let q = inQuote {
                    if b == q { inQuote = nil }
                    pos += 1
                    continue
                }
                if b == 0x22 || b == 0x27 {
                    inQuote = b
                    pos += 1
                    continue
                }
                // Reject internal DTD subset `[` (prevents XXE / entity definitions).
                if b == 0x5B {
                    return false
                }
                if b == 0x3E { // '>'
                    pos += 1
                    return true
                }
                pos += 1
            }
            return false
        }

        private mutating func readOpenTag() -> OpenTag? {
            guard pos < bytes.count, bytes[pos] == 0x3C else { return nil } // '<'
            if pos + 1 < bytes.count,
               bytes[pos + 1] == 0x2F || bytes[pos + 1] == 0x21 || bytes[pos + 1] == 0x3F {
                return nil
            }
            pos += 1
            let nameStart = pos
            while pos < bytes.count, isXMLTagNameByte(bytes[pos]) {
                pos += 1
            }
            let nameEnd = pos
            guard nameEnd > nameStart, pos < bytes.count else { return nil }
            let delimiter = bytes[pos]
            guard isASCIIWhitespace(delimiter) || delimiter == 0x2F || delimiter == 0x3E else {
                return nil
            }

            var inQuote: UInt8?
            while pos < bytes.count {
                let b = bytes[pos]
                if let q = inQuote {
                    if b == q { inQuote = nil }
                    pos += 1
                    continue
                }
                if b == 0x22 || b == 0x27 {
                    inQuote = b
                    pos += 1
                    continue
                }
                if b == 0x3C { // unexpected '<' inside tag
                    return nil
                }
                if b == 0x2F { // '/>'
                    guard pos + 1 < bytes.count, bytes[pos + 1] == 0x3E else { return nil }
                    pos += 2
                    return OpenTag(nameRange: nameStart..<nameEnd, isSelfClosing: true)
                }
                if b == 0x3E { // '>'
                    pos += 1
                    return OpenTag(nameRange: nameStart..<nameEnd, isSelfClosing: false)
                }
                pos += 1
            }
            return nil
        }

        private mutating func consumeCloseTag(expected: [UInt8]) -> Bool {
            let saved = pos
            guard pos + 2 < bytes.count, bytes[pos] == 0x3C, bytes[pos + 1] == 0x2F else {
                return false
            }
            pos += 2
            let nameStart = pos
            while pos < bytes.count, isXMLTagNameByte(bytes[pos]) {
                pos += 1
            }
            let nameEnd = pos
            guard equalsASCII(bytes, range: nameStart..<nameEnd, ascii: expected) else {
                pos = saved
                return false
            }
            skipWhitespace()
            guard pos < bytes.count, bytes[pos] == 0x3E else {
                pos = saved
                return false
            }
            pos += 1
            return true
        }

        private mutating func consumeEmptyCloseTag(expected: [UInt8]) -> Bool {
            skipWhitespace()
            return consumeCloseTag(expected: expected)
        }

        private mutating func scanTextUntilCloseTag(expected: [UInt8]) -> Range<Int>? {
            let textStart = pos
            while pos < bytes.count {
                if bytes[pos] == 0x3C { // '<'
                    if matches(Self.cdataPrefix) {
                        return nil
                    }
                    let textEnd = pos
                    guard consumeCloseTag(expected: expected) else {
                        return nil
                    }
                    return textStart..<textEnd
                }
                pos += 1
            }
            return nil
        }

        private func matches(_ needle: [UInt8]) -> Bool {
            matchesPrefix(bytes, at: pos, ascii: needle)
        }

        private func isXMLTagNameByte(_ b: UInt8) -> Bool {
            (b >= 0x41 && b <= 0x5A)
                || (b >= 0x61 && b <= 0x7A)
                || (b >= 0x30 && b <= 0x39)
                || b == 0x5F || b == 0x2D || b == 0x3A
        }

        // MARK: - XML Key & Value Decoding

        private func classifyXMLKey(range: Range<Int>) -> Result<AllowlistedKey, LaunchdPlistReadFailure> {
            var hasAmpersand = false
            var i = range.lowerBound
            while i < range.upperBound {
                if bytes[i] == 0x26 {
                    hasAmpersand = true
                    break
                }
                i += 1
            }
            if !hasAmpersand {
                return .success(matchAllowlistedKey(utf8Bytes: bytes, range: range))
            }
            switch unescapeXMLBytes(range: range) {
            case .success(var decoded):
                defer { zeroByteArray(&decoded) }
                return .success(matchAllowlistedKey(array: decoded))
            case .failure(let failure):
                return .failure(failure)
            }
        }

        private func decodeXMLString(
            range: Range<Int>,
            maxBytes: Int?
        ) -> DecodedStringOutcome {
            var hasAmpersand = false
            var i = range.lowerBound
            while i < range.upperBound {
                if bytes[i] == 0x26 {
                    hasAmpersand = true
                    break
                }
                i += 1
            }

            if !hasAmpersand {
                if let maxBytes, range.count > maxBytes {
                    return .exceedsByteLimit
                }
                let slice = UnsafeRawBufferPointer(rebasing: bytes[range])
                guard let text = String(bytes: slice, encoding: .utf8) else {
                    return .malformedEncoding
                }
                return .decoded(recordMaterializedString(text))
            }

            switch unescapeXMLBytes(range: range) {
            case .success(var unescaped):
                defer { zeroByteArray(&unescaped) }
                if let maxBytes, unescaped.count > maxBytes {
                    return .exceedsByteLimit
                }
                guard let text = String(bytes: unescaped, encoding: .utf8) else {
                    return .malformedEncoding
                }
                return .decoded(recordMaterializedString(text))
            case .failure:
                return .malformedEncoding
            }
        }

        /// Decodes `argv[1]` under `.executableAndScriptPath` ONLY when the unescaped
        /// value begins with `"/"` or `"~/"`. Otherwise materializes zero `String`s.
        private func decodeXMLStringIfPathPrefixed(
            range: Range<Int>
        ) -> Result<String?, LaunchdPlistReadFailure> {
            guard !range.isEmpty else { return .success(nil) }

            let firstByte = bytes[range.lowerBound]
            if firstByte != 0x2F && firstByte != 0x7E && firstByte != 0x26 {
                return .success(nil)
            }

            var hasAmpersand = false
            var i = range.lowerBound
            while i < range.upperBound {
                if bytes[i] == 0x26 {
                    hasAmpersand = true
                    break
                }
                i += 1
            }

            if !hasAmpersand {
                let startsSlash = firstByte == 0x2F
                let startsHomeSlash = firstByte == 0x7E && range.count >= 2 && bytes[range.lowerBound + 1] == 0x2F
                guard startsSlash || startsHomeSlash else {
                    return .success(nil)
                }
                let slice = UnsafeRawBufferPointer(rebasing: bytes[range])
                guard let text = String(bytes: slice, encoding: .utf8) else {
                    return .failure(.malformed)
                }
                return .success(recordMaterializedString(text))
            }

            switch unescapeXMLBytes(range: range) {
            case .success(var unescaped):
                defer { zeroByteArray(&unescaped) }
                guard hasPathPrefix(unescaped) else {
                    return .success(nil)
                }
                guard let text = String(bytes: unescaped, encoding: .utf8) else {
                    return .failure(.malformed)
                }
                return .success(recordMaterializedString(text))
            case .failure(let failure):
                return .failure(failure)
            }
        }

        private func unescapeXMLBytes(range: Range<Int>) -> Result<[UInt8], LaunchdPlistReadFailure> {
            var output: [UInt8] = []
            output.reserveCapacity(range.count)
            var i = range.lowerBound
            while i < range.upperBound {
                let b = bytes[i]
                if b != 0x26 { // '&'
                    output.append(b)
                    i += 1
                    continue
                }
                // Find ';'
                var semi = i + 1
                while semi < range.upperBound && bytes[semi] != 0x3B && (semi - i) <= 12 {
                    semi += 1
                }
                guard semi < range.upperBound, bytes[semi] == 0x3B else {
                    zeroByteArray(&output)
                    return .failure(.malformed)
                }
                let entityRange = (i + 1)..<semi
                guard !entityRange.isEmpty else {
                    zeroByteArray(&output)
                    return .failure(.malformed)
                }

                if equalsASCII(bytes, range: entityRange, ascii: [0x61, 0x6D, 0x70]) { // amp
                    output.append(0x26)
                } else if equalsASCII(bytes, range: entityRange, ascii: [0x6C, 0x74]) { // lt
                    output.append(0x3C)
                } else if equalsASCII(bytes, range: entityRange, ascii: [0x67, 0x74]) { // gt
                    output.append(0x3E)
                } else if equalsASCII(bytes, range: entityRange, ascii: [0x71, 0x75, 0x6F, 0x74]) { // quot
                    output.append(0x22)
                } else if equalsASCII(bytes, range: entityRange, ascii: [0x61, 0x70, 0x6F, 0x73]) { // apos
                    output.append(0x27)
                } else if bytes[entityRange.lowerBound] == 0x23 { // '#'
                    guard let scalar = parseNumericEntity(range: (entityRange.lowerBound + 1)..<entityRange.upperBound) else {
                        zeroByteArray(&output)
                        return .failure(.malformed)
                    }
                    for utf8Byte in scalar.utf8 {
                        output.append(utf8Byte)
                    }
                } else {
                    zeroByteArray(&output)
                    return .failure(.malformed)
                }

                i = semi + 1
            }
            return .success(output)
        }

        private func parseNumericEntity(range: Range<Int>) -> Unicode.Scalar? {
            guard !range.isEmpty else { return nil }
            var idx = range.lowerBound
            let isHex: Bool
            if bytes[idx] == 0x78 || bytes[idx] == 0x58 { // 'x' or 'X'
                isHex = true
                idx += 1
            } else {
                isHex = false
            }
            guard idx < range.upperBound else { return nil }

            var value: UInt32 = 0
            while idx < range.upperBound {
                let b = bytes[idx]
                let digit: UInt32
                if isHex {
                    if b >= 0x30 && b <= 0x39 {
                        digit = UInt32(b - 0x30)
                    } else if b >= 0x41 && b <= 0x46 {
                        digit = UInt32(b - 0x41) + 10
                    } else if b >= 0x61 && b <= 0x66 {
                        digit = UInt32(b - 0x61) + 10
                    } else {
                        return nil
                    }
                    let (shifted, overflow1) = value.multipliedReportingOverflow(by: 16)
                    let (sum, overflow2) = shifted.addingReportingOverflow(digit)
                    if overflow1 || overflow2 || sum > 0x10FFFF { return nil }
                    value = sum
                } else {
                    guard b >= 0x30 && b <= 0x39 else { return nil }
                    digit = UInt32(b - 0x30)
                    let (shifted, overflow1) = value.multipliedReportingOverflow(by: 10)
                    let (sum, overflow2) = shifted.addingReportingOverflow(digit)
                    if overflow1 || overflow2 || sum > 0x10FFFF { return nil }
                    value = sum
                }
                idx += 1
            }
            // XML 1.0 forbids U+0000 (NUL) character references (`&#0;` / `&#x0;`).
            guard value != 0 else { return nil }
            return Unicode.Scalar(value)
        }

        private func parseInt64(range: Range<Int>) -> Int64? {
            var start = range.lowerBound
            var end = range.upperBound
            while start < end && isASCIIWhitespace(bytes[start]) { start += 1 }
            while end > start && isASCIIWhitespace(bytes[end - 1]) { end -= 1 }
            guard start < end else { return nil }

            var negative = false
            if bytes[start] == 0x2D { // '-'
                negative = true
                start += 1
            } else if bytes[start] == 0x2B { // '+'
                start += 1
            }
            guard start < end else { return nil }

            var isHex = false
            if start + 1 < end && bytes[start] == 0x30 && (bytes[start + 1] == 0x78 || bytes[start + 1] == 0x58) {
                isHex = true
                start += 2
                guard start < end else { return nil }
            }

            var magnitude: UInt64 = 0
            let base: UInt64 = isHex ? 16 : 10
            var i = start
            while i < end {
                let b = bytes[i]
                let digit: UInt64
                if b >= 0x30 && b <= 0x39 {
                    digit = UInt64(b - 0x30)
                } else if isHex && b >= 0x41 && b <= 0x46 {
                    digit = UInt64(b - 0x41) + 10
                } else if isHex && b >= 0x61 && b <= 0x66 {
                    digit = UInt64(b - 0x61) + 10
                } else {
                    return nil
                }
                let (mul, overflow1) = magnitude.multipliedReportingOverflow(by: base)
                let (add, overflow2) = mul.addingReportingOverflow(digit)
                if overflow1 || overflow2 { return nil }
                magnitude = add
                i += 1
            }

            if negative {
                let minMag = UInt64(Int64.max) + 1
                if magnitude == minMag { return Int64.min }
                guard magnitude <= UInt64(Int64.max) else { return nil }
                return -Int64(magnitude)
            } else {
                guard magnitude <= UInt64(Int64.max) else { return nil }
                return Int64(magnitude)
            }
        }

        private func parseDouble(range: Range<Int>) -> Double? {
            var start = range.lowerBound
            var end = range.upperBound
            while start < end && isASCIIWhitespace(bytes[start]) { start += 1 }
            while end > start && isASCIIWhitespace(bytes[end - 1]) { end -= 1 }
            guard start < end, end - start <= 64 else { return nil }
            // Pure ASCII numeric check so we never materialize arbitrary text.
            var buf: [CChar] = []
            buf.reserveCapacity(end - start + 1)
            for i in start..<end {
                let b = bytes[i]
                let allowed = (b >= 0x30 && b <= 0x39)
                    || b == 0x2E || b == 0x2B || b == 0x2D || b == 0x65 || b == 0x45
                guard allowed else { return nil }
                buf.append(CChar(bitPattern: b))
            }
            buf.append(0)
            let expectedLength = end - start
            return buf.withUnsafeBufferPointer { ptr -> Double? in
                guard let base = ptr.baseAddress else { return nil }
                var endPtr: UnsafeMutablePointer<CChar>?
                // Explicitly pass `nil` locale_t to force POSIX C locale regardless of process LC_NUMERIC.
                let val = strtod_l(base, &endPtr, nil)
                guard let endPtr else { return nil }
                let consumed = UnsafePointer(endPtr) - base
                guard consumed == expectedLength, val.isFinite else { return nil }
                return val
            }
        }
    }

    // MARK: - Handwritten Binary Plist (`bplist00`) Reader

    private struct BinaryPlistParser {
        let bytes: UnsafeRawBufferPointer
        let argumentPolicy: ArgumentPolicy

        private var offsetIntSize: Int = 0
        private var objectRefSize: Int = 0
        private var numObjects: UInt64 = 0
        private var topObjectIndex: UInt64 = 0
        private var offsetTableOffset: Int = 0

        init(bytes: UnsafeRawBufferPointer, argumentPolicy: ArgumentPolicy) {
            self.bytes = bytes
            self.argumentPolicy = argumentPolicy
        }

        mutating func parse() -> Result<LaunchdPlistAllowlistedFields, LaunchdPlistReadFailure> {
            // 8-byte header + 32-byte trailer minimum.
            guard bytes.count >= 40 else {
                return .failure(.malformed)
            }

            let trailerOffset = bytes.count - 32
            let rawOffsetIntSize = Int(bytes[trailerOffset + 6])
            let rawObjectRefSize = Int(bytes[trailerOffset + 7])
            guard (1...8).contains(rawOffsetIntSize), (1...8).contains(rawObjectRefSize) else {
                return .failure(.malformed)
            }

            let parsedNumObjects = readBigEndianUInt64(at: trailerOffset + 8, width: 8)
            let parsedTopObject = readBigEndianUInt64(at: trailerOffset + 16, width: 8)
            let parsedOffsetTableOffset = readBigEndianUInt64(at: trailerOffset + 24, width: 8)

            guard parsedNumObjects > 0,
                  parsedTopObject < parsedNumObjects,
                  parsedOffsetTableOffset >= 8,
                  parsedOffsetTableOffset < UInt64(trailerOffset) else {
                return .failure(.malformed)
            }

            let (tableByteLength, mulOverflow) = parsedNumObjects.multipliedReportingOverflow(by: UInt64(rawOffsetIntSize))
            guard !mulOverflow else { return .failure(.malformed) }
            let (tableEnd, addOverflow) = parsedOffsetTableOffset.addingReportingOverflow(tableByteLength)
            guard !addOverflow, tableEnd <= UInt64(trailerOffset) else {
                return .failure(.malformed)
            }

            self.offsetIntSize = rawOffsetIntSize
            self.objectRefSize = rawObjectRefSize
            self.numObjects = parsedNumObjects
            self.topObjectIndex = parsedTopObject
            self.offsetTableOffset = Int(parsedOffsetTableOffset)

            // Structural validation pass: validates bounds, cycles, and depth <= 8
            // across all reachable containers WITHOUT reading or decoding any string/data payloads.
            var activeStack = Set<UInt64>()
            var cachedContainerHeight: [UInt64: Int] = [:]
            if case .failure(let failure) = validateStructure(
                objectIndex: topObjectIndex,
                containerDepth: 1,
                activeStack: &activeStack,
                cachedContainerHeight: &cachedContainerHeight
            ) {
                return .failure(failure)
            }

            // Root object must be a dictionary (0xD0).
            guard let topOffset = objectOffset(for: topObjectIndex) else {
                return .failure(.malformed)
            }
            let marker = bytes[topOffset]
            guard (marker & 0xF0) == 0xD0 else {
                return .failure(.malformed)
            }
            guard let (pairCount, refsStart) = readCount(at: topOffset, lowNibble: marker & 0x0F),
                  let countInt = Int(exactly: pairCount) else {
                return .failure(.malformed)
            }
            let (valRefsStart, okBounds) = dictRefOffsets(refsStart: refsStart, count: pairCount)
            guard okBounds else { return .failure(.malformed) }

            var builder = FieldBuilder()
            for i in 0..<countInt {
                guard let keyRef = readObjectRef(baseOffset: refsStart, index: i),
                      let valRef = readObjectRef(baseOffset: valRefsStart, index: i) else {
                    return .failure(.malformed)
                }

                guard let key = classifyBinaryKey(objectIndex: keyRef) else {
                    return .failure(.malformed)
                }

                switch key {
                case .label:
                    if let failure = assignBinaryString(valRef, into: &builder.label) { return .failure(failure) }
                case .program:
                    if let failure = assignBinaryString(valRef, into: &builder.program) { return .failure(failure) }
                case .bundleProgram:
                    if let failure = assignBinaryString(valRef, into: &builder.bundleProgram) { return .failure(failure) }
                case .workingDirectory:
                    if let failure = assignBinaryString(valRef, into: &builder.workingDirectory) { return .failure(failure) }
                case .standardOutPath:
                    if let failure = assignBinaryString(valRef, into: &builder.standardOutPath) { return .failure(failure) }
                case .standardErrorPath:
                    if let failure = assignBinaryString(valRef, into: &builder.standardErrorPath) { return .failure(failure) }
                case .runAtLoad:
                    builder.runAtLoad = tryDecodeBoolLike(objectIndex: valRef) ?? false
                case .keepAlive:
                    builder.keepAlive = tryDecodeKeepAlive(objectIndex: valRef) ?? false
                case .startInterval:
                    builder.startInterval = tryDecodeInt64(objectIndex: valRef).flatMap(Int.init(exactly:))
                case .startCalendarInterval:
                    builder.hasStartCalendarInterval = true
                case .disabled:
                    builder.legacyDisabledKey = tryDecodeStrictBool(objectIndex: valRef)
                case .programArguments:
                    if let failure = decodeProgramArguments(objectIndex: valRef, into: &builder) {
                        return .failure(failure)
                    }
                case .environmentVariables:
                    // Record key presence only; NEVER follow or decode child keys or values.
                    builder.sawEnvironmentVariablesKey = true
                case .other:
                    // Ignore non-allowlisted keys without decoding their values.
                    break
                }
            }

            return .success(builder.build())
        }

        // MARK: - Structural Validation (Cycle, Depth & Bounds — Zero String Decoding)

        private func validateStructure(
            objectIndex: UInt64,
            containerDepth: Int,
            activeStack: inout Set<UInt64>,
            cachedContainerHeight: inout [UInt64: Int]
        ) -> Result<Int, LaunchdPlistReadFailure> {
            if activeStack.contains(objectIndex) {
                return .failure(.malformed)
            }
            if let cached = cachedContainerHeight[objectIndex] {
                if cached > 0 {
                    let (maxReached, overflow) = containerDepth.addingReportingOverflow(cached - 1)
                    if overflow || maxReached > maximumNestingDepth {
                        return .failure(.depthExceeded)
                    }
                }
                return .success(cached)
            }

            guard let offset = objectOffset(for: objectIndex) else {
                return .failure(.malformed)
            }
            let marker = bytes[offset]
            let high = marker & 0xF0
            let low = marker & 0x0F

            switch high {
            case 0x00:
                // null (0x00), false (0x08), true (0x09), fill (0x0F)
                guard marker == 0x00 || marker == 0x08 || marker == 0x09 || marker == 0x0F else {
                    return .failure(.malformed)
                }
                cachedContainerHeight[objectIndex] = 0
                return .success(0)

            case 0x10:
                // integer: 2^low bytes (low in 0...4)
                guard low <= 4 else { return .failure(.malformed) }
                let byteLen = 1 << Int(low)
                let (end, overflow) = offset.addingReportingOverflow(1 + byteLen)
                guard !overflow, end <= offsetTableOffset else { return .failure(.malformed) }
                cachedContainerHeight[objectIndex] = 0
                return .success(0)

            case 0x20:
                // real: 4 bytes (low=2) or 8 bytes (low=3)
                guard low == 2 || low == 3 else { return .failure(.malformed) }
                let byteLen = 1 << Int(low)
                let (end, overflow) = offset.addingReportingOverflow(1 + byteLen)
                guard !overflow, end <= offsetTableOffset else { return .failure(.malformed) }
                cachedContainerHeight[objectIndex] = 0
                return .success(0)

            case 0x30:
                // date: marker 0x33 + 8 bytes
                guard marker == 0x33 else { return .failure(.malformed) }
                let (end, overflow) = offset.addingReportingOverflow(9)
                guard !overflow, end <= offsetTableOffset else { return .failure(.malformed) }
                cachedContainerHeight[objectIndex] = 0
                return .success(0)

            case 0x40, 0x50, 0x70:
                // data / ASCII string / UTF-8 string (1 byte per unit)
                guard let (count, dataOffset) = readCount(at: offset, lowNibble: low) else {
                    return .failure(.malformed)
                }
                let (end, overflow) = UInt64(dataOffset).addingReportingOverflow(count)
                guard !overflow, end <= UInt64(offsetTableOffset) else {
                    return .failure(.malformed)
                }
                cachedContainerHeight[objectIndex] = 0
                return .success(0)

            case 0x60:
                // UTF-16BE string (2 bytes per unit)
                guard let (count, dataOffset) = readCount(at: offset, lowNibble: low) else {
                    return .failure(.malformed)
                }
                let (byteLen, mulOverflow) = count.multipliedReportingOverflow(by: 2)
                guard !mulOverflow else { return .failure(.malformed) }
                let (end, addOverflow) = UInt64(dataOffset).addingReportingOverflow(byteLen)
                guard !addOverflow, end <= UInt64(offsetTableOffset) else {
                    return .failure(.malformed)
                }
                cachedContainerHeight[objectIndex] = 0
                return .success(0)

            case 0x80:
                // UID: low + 1 bytes
                let byteLen = Int(low) + 1
                let (end, overflow) = offset.addingReportingOverflow(1 + byteLen)
                guard !overflow, end <= offsetTableOffset else { return .failure(.malformed) }
                cachedContainerHeight[objectIndex] = 0
                return .success(0)

            case 0xA0, 0xC0:
                // Array / Set container
                guard containerDepth <= maximumNestingDepth else {
                    return .failure(.depthExceeded)
                }
                guard let (count, refsStart) = readCount(at: offset, lowNibble: low),
                      let countInt = Int(exactly: count) else {
                    return .failure(.malformed)
                }
                let (refBytes, mulOverflow) = count.multipliedReportingOverflow(by: UInt64(objectRefSize))
                guard !mulOverflow else { return .failure(.malformed) }
                let (refsEnd, addOverflow) = UInt64(refsStart).addingReportingOverflow(refBytes)
                guard !addOverflow, refsEnd <= UInt64(offsetTableOffset) else {
                    return .failure(.malformed)
                }

                activeStack.insert(objectIndex)
                defer { activeStack.remove(objectIndex) }

                var maxChildHeight = 0
                for i in 0..<countInt {
                    guard let childRef = readObjectRef(baseOffset: refsStart, index: i) else {
                        return .failure(.malformed)
                    }
                    switch validateStructure(
                        objectIndex: childRef,
                        containerDepth: containerDepth + 1,
                        activeStack: &activeStack,
                        cachedContainerHeight: &cachedContainerHeight
                    ) {
                    case .success(let childHeight):
                        if childHeight > maxChildHeight { maxChildHeight = childHeight }
                    case .failure(let failure):
                        return .failure(failure)
                    }
                }
                let height = maxChildHeight + 1
                cachedContainerHeight[objectIndex] = height
                return .success(height)

            case 0xD0:
                // Dictionary container
                guard containerDepth <= maximumNestingDepth else {
                    return .failure(.depthExceeded)
                }
                guard let (pairCount, refsStart) = readCount(at: offset, lowNibble: low),
                      let countInt = Int(exactly: pairCount) else {
                    return .failure(.malformed)
                }
                let (valRefsStart, okBounds) = dictRefOffsets(refsStart: refsStart, count: pairCount)
                guard okBounds else { return .failure(.malformed) }

                activeStack.insert(objectIndex)
                defer { activeStack.remove(objectIndex) }

                var maxChildHeight = 0
                for i in 0..<countInt {
                    guard let keyRef = readObjectRef(baseOffset: refsStart, index: i),
                          let valRef = readObjectRef(baseOffset: valRefsStart, index: i) else {
                        return .failure(.malformed)
                    }
                    switch validateStructure(
                        objectIndex: keyRef,
                        containerDepth: containerDepth + 1,
                        activeStack: &activeStack,
                        cachedContainerHeight: &cachedContainerHeight
                    ) {
                    case .success(let keyHeight):
                        if keyHeight > maxChildHeight { maxChildHeight = keyHeight }
                    case .failure(let failure):
                        return .failure(failure)
                    }
                    switch validateStructure(
                        objectIndex: valRef,
                        containerDepth: containerDepth + 1,
                        activeStack: &activeStack,
                        cachedContainerHeight: &cachedContainerHeight
                    ) {
                    case .success(let valHeight):
                        if valHeight > maxChildHeight { maxChildHeight = valHeight }
                    case .failure(let failure):
                        return .failure(failure)
                    }
                }
                let height = maxChildHeight + 1
                cachedContainerHeight[objectIndex] = height
                return .success(height)

            default:
                return .failure(.malformed)
            }
        }

        // MARK: - Binary Plist Decoding Helpers

        private func objectOffset(for index: UInt64) -> Int? {
            guard index < numObjects else { return nil }
            let (entryDelta, mulOverflow) = index.multipliedReportingOverflow(by: UInt64(offsetIntSize))
            guard !mulOverflow else { return nil }
            let (entryPosU64, addOverflow) = UInt64(offsetTableOffset).addingReportingOverflow(entryDelta)
            guard !addOverflow, let entryPos = Int(exactly: entryPosU64),
                  entryPos + offsetIntSize <= bytes.count - 32 else {
                return nil
            }
            let objOffsetU64 = readBigEndianUInt64(at: entryPos, width: offsetIntSize)
            guard objOffsetU64 >= 8, objOffsetU64 < UInt64(offsetTableOffset),
                  let objOffset = Int(exactly: objOffsetU64) else {
                return nil
            }
            return objOffset
        }

        private func readBigEndianUInt64(at offset: Int, width: Int) -> UInt64 {
            var value: UInt64 = 0
            for i in 0..<width {
                value = (value << 8) | UInt64(bytes[offset + i])
            }
            return value
        }

        private func readCount(at offset: Int, lowNibble: UInt8) -> (UInt64, Int)? {
            if lowNibble != 0x0F {
                let next = offset + 1
                guard next <= offsetTableOffset else { return nil }
                return (UInt64(lowNibble), next)
            }
            let intMarkerOffset = offset + 1
            guard intMarkerOffset < offsetTableOffset else { return nil }
            let intMarker = bytes[intMarkerOffset]
            guard (intMarker & 0xF0) == 0x10 else { return nil }
            let sizeExp = intMarker & 0x0F
            guard sizeExp <= 3 else { return nil } // 1, 2, 4, or 8 bytes
            let byteWidth = 1 << Int(sizeExp)
            let dataStart = intMarkerOffset + 1
            let (afterInt, overflow) = dataStart.addingReportingOverflow(byteWidth)
            guard !overflow, afterInt <= offsetTableOffset else { return nil }
            let count = readBigEndianUInt64(at: dataStart, width: byteWidth)
            // Negative 8-byte signed count is invalid.
            if byteWidth == 8 && count > UInt64(Int64.max) {
                return nil
            }
            return (count, afterInt)
        }

        private func dictRefOffsets(refsStart: Int, count: UInt64) -> (valRefsStart: Int, valid: Bool) {
            let (halfBytes, mulOverflow) = count.multipliedReportingOverflow(by: UInt64(objectRefSize))
            guard !mulOverflow else { return (0, false) }
            let (valStartU64, addOverflow1) = UInt64(refsStart).addingReportingOverflow(halfBytes)
            guard !addOverflow1 else { return (0, false) }
            let (totalEndU64, addOverflow2) = valStartU64.addingReportingOverflow(halfBytes)
            guard !addOverflow2,
                  totalEndU64 <= UInt64(offsetTableOffset),
                  let valStart = Int(exactly: valStartU64) else {
                return (0, false)
            }
            return (valStart, true)
        }

        private func readObjectRef(baseOffset: Int, index: Int) -> UInt64? {
            let (delta, mulOverflow) = index.multipliedReportingOverflow(by: objectRefSize)
            guard !mulOverflow else { return nil }
            let (pos, addOverflow) = baseOffset.addingReportingOverflow(delta)
            guard !addOverflow, pos + objectRefSize <= offsetTableOffset else { return nil }
            let ref = readBigEndianUInt64(at: pos, width: objectRefSize)
            guard ref < numObjects else { return nil }
            return ref
        }

        private func classifyBinaryKey(objectIndex: UInt64) -> AllowlistedKey? {
            guard let offset = objectOffset(for: objectIndex) else { return nil }
            let marker = bytes[offset]
            let high = marker & 0xF0
            let low = marker & 0x0F
            switch high {
            case 0x50, 0x70:
                guard let (count, dataOffset) = readCount(at: offset, lowNibble: low),
                      let len = Int(exactly: count),
                      dataOffset + len <= offsetTableOffset else {
                    return nil
                }
                return matchAllowlistedKey(utf8Bytes: bytes, range: dataOffset..<(dataOffset + len))
            case 0x60:
                guard let (count, dataOffset) = readCount(at: offset, lowNibble: low),
                      let unitCount = Int(exactly: count) else {
                    return nil
                }
                let (byteLen, mulOverflow) = unitCount.multipliedReportingOverflow(by: 2)
                guard !mulOverflow, dataOffset + byteLen <= offsetTableOffset else { return nil }
                return matchAllowlistedKeyUTF16BE(bytes: bytes, dataOffset: dataOffset, unitCount: unitCount)
            default:
                return nil
            }
        }

        private func assignBinaryString(
            _ objectIndex: UInt64,
            into target: inout String?
        ) -> LaunchdPlistReadFailure? {
            switch decodeBinaryString(objectIndex: objectIndex, maxBytes: nil) {
            case .decoded(let value):
                target = value
                return nil
            case .wrongType, .exceedsByteLimit:
                target = nil
                return nil
            case .malformedEncoding:
                return .malformed
            }
        }

        private func decodeBinaryString(objectIndex: UInt64, maxBytes: Int?) -> DecodedStringOutcome {
            guard let offset = objectOffset(for: objectIndex) else { return .malformedEncoding }
            let marker = bytes[offset]
            let high = marker & 0xF0
            let low = marker & 0x0F
            switch high {
            case 0x50:
                // bplist00 ASCII string: strictly 7-bit ASCII bytes (0x00...0x7F).
                guard let (count, dataOffset) = readCount(at: offset, lowNibble: low),
                      let len = Int(exactly: count),
                      dataOffset + len <= offsetTableOffset else {
                    return .malformedEncoding
                }
                for i in 0..<len {
                    if bytes[dataOffset + i] >= 0x80 {
                        return .malformedEncoding
                    }
                }
                if let maxBytes, len > maxBytes {
                    return .exceedsByteLimit
                }
                let slice = UnsafeRawBufferPointer(rebasing: bytes[dataOffset..<(dataOffset + len)])
                guard let text = String(bytes: slice, encoding: .utf8) else {
                    return .malformedEncoding
                }
                return .decoded(recordMaterializedString(text))

            case 0x70:
                // bplist00 UTF-8 string: strictly valid UTF-8.
                guard let (count, dataOffset) = readCount(at: offset, lowNibble: low),
                      let len = Int(exactly: count),
                      dataOffset + len <= offsetTableOffset else {
                    return .malformedEncoding
                }
                if let maxBytes, len > maxBytes {
                    return .exceedsByteLimit
                }
                let slice = UnsafeRawBufferPointer(rebasing: bytes[dataOffset..<(dataOffset + len)])
                guard let text = String(bytes: slice, encoding: .utf8) else {
                    return .malformedEncoding
                }
                return .decoded(recordMaterializedString(text))

            case 0x60:
                // bplist00 UTF-16BE string: strictly reject lone surrogates for both
                // bounded (`maxBytes != nil`) and unbounded (`maxBytes == nil`) reads.
                guard let (count, dataOffset) = readCount(at: offset, lowNibble: low),
                      let unitCount = Int(exactly: count) else {
                    return .malformedEncoding
                }
                let (byteLen, mulOverflow) = unitCount.multipliedReportingOverflow(by: 2)
                guard !mulOverflow, dataOffset + byteLen <= offsetTableOffset else {
                    return .malformedEncoding
                }
                var units = [UInt16](repeating: 0, count: unitCount)
                defer { zeroUInt16Array(&units) }
                for i in 0..<unitCount {
                    let pos = dataOffset + i * 2
                    units[i] = (UInt16(bytes[pos]) << 8) | UInt16(bytes[pos + 1])
                }

                var utf8Out: [UInt8] = []
                utf8Out.reserveCapacity(maxBytes.map { min($0, unitCount * 3) } ?? (unitCount * 3))
                defer { zeroByteArray(&utf8Out) }

                var iterator = units.makeIterator()
                var decoder = UTF16()
                decodeLoop: while true {
                    switch decoder.decode(&iterator) {
                    case .scalarValue(let scalar):
                        let scalarUTF8 = scalar.utf8
                        if let maxBytes, utf8Out.count + scalarUTF8.count > maxBytes {
                            return .exceedsByteLimit
                        }
                        for b in scalarUTF8 { utf8Out.append(b) }
                    case .emptyInput:
                        break decodeLoop
                    case .error:
                        return .malformedEncoding
                    }
                }
                guard let text = String(bytes: utf8Out, encoding: .utf8) else {
                    return .malformedEncoding
                }
                return .decoded(recordMaterializedString(text))

            default:
                return .wrongType
            }
        }

        private func decodeBinaryStringIfPathPrefixed(objectIndex: UInt64) -> DecodedStringOutcome {
            guard let offset = objectOffset(for: objectIndex) else { return .malformedEncoding }
            let marker = bytes[offset]
            let high = marker & 0xF0
            let low = marker & 0x0F
            switch high {
            case 0x50, 0x70:
                guard let (count, dataOffset) = readCount(at: offset, lowNibble: low),
                      let len = Int(exactly: count),
                      dataOffset + len <= offsetTableOffset else {
                    return .malformedEncoding
                }
                guard len > 0 else { return .wrongType }
                let first = bytes[dataOffset]
                let isPath = (first == 0x2F) || (first == 0x7E && len >= 2 && bytes[dataOffset + 1] == 0x2F)
                guard isPath else { return .wrongType }
                return decodeBinaryString(objectIndex: objectIndex, maxBytes: nil)

            case 0x60:
                guard let (count, dataOffset) = readCount(at: offset, lowNibble: low),
                      let unitCount = Int(exactly: count) else {
                    return .malformedEncoding
                }
                let (byteLen, mulOverflow) = unitCount.multipliedReportingOverflow(by: 2)
                guard !mulOverflow, dataOffset + byteLen <= offsetTableOffset else {
                    return .malformedEncoding
                }
                guard unitCount > 0 else { return .wrongType }
                let firstUnit = (UInt16(bytes[dataOffset]) << 8) | UInt16(bytes[dataOffset + 1])
                let isSlash = (firstUnit == 0x002F)
                let isHomeSlash: Bool = {
                    guard firstUnit == 0x007E, unitCount >= 2 else { return false }
                    let secondUnit = (UInt16(bytes[dataOffset + 2]) << 8) | UInt16(bytes[dataOffset + 3])
                    return secondUnit == 0x002F
                }()
                guard isSlash || isHomeSlash else { return .wrongType }
                return decodeBinaryString(objectIndex: objectIndex, maxBytes: nil)

            default:
                return .wrongType
            }
        }

        private func tryDecodeStrictBool(objectIndex: UInt64) -> Bool? {
            guard let offset = objectOffset(for: objectIndex) else { return nil }
            switch bytes[offset] {
            case 0x08: return false
            case 0x09: return true
            default: return nil
            }
        }

        private func tryDecodeInt64(objectIndex: UInt64) -> Int64? {
            guard let offset = objectOffset(for: objectIndex) else { return nil }
            let marker = bytes[offset]
            guard (marker & 0xF0) == 0x10 else { return nil }
            let low = marker & 0x0F
            guard low <= 4 else { return nil }
            let byteLen = 1 << Int(low)
            guard offset + 1 + byteLen <= offsetTableOffset else { return nil }
            switch byteLen {
            case 1, 2, 4:
                // Apple bplist00 stores 1, 2, and 4 byte integers unsigned.
                return Int64(readBigEndianUInt64(at: offset + 1, width: byteLen))
            case 8:
                return Int64(bitPattern: readBigEndianUInt64(at: offset + 1, width: 8))
            case 16:
                // Signed 128-bit integer: accept only values representable in Int64.
                let hi = readBigEndianUInt64(at: offset + 1, width: 8)
                let lo = readBigEndianUInt64(at: offset + 9, width: 8)
                let signedLo = Int64(bitPattern: lo)
                if hi == 0 && signedLo >= 0 { return signedLo }
                if hi == UInt64.max && signedLo < 0 { return signedLo }
                return nil
            default:
                return nil
            }
        }

        private func tryDecodeReal(objectIndex: UInt64) -> Double? {
            guard let offset = objectOffset(for: objectIndex) else { return nil }
            let marker = bytes[offset]
            guard (marker & 0xF0) == 0x20 else { return nil }
            let low = marker & 0x0F
            if low == 2 {
                guard offset + 5 <= offsetTableOffset else { return nil }
                let bits = UInt32(readBigEndianUInt64(at: offset + 1, width: 4))
                return Double(Float(bitPattern: bits))
            } else if low == 3 {
                guard offset + 9 <= offsetTableOffset else { return nil }
                let bits = readBigEndianUInt64(at: offset + 1, width: 8)
                return Double(bitPattern: bits)
            }
            return nil
        }

        private func tryDecodeBoolLike(objectIndex: UInt64) -> Bool? {
            if let b = tryDecodeStrictBool(objectIndex: objectIndex) { return b }
            if let n = tryDecodeInt64(objectIndex: objectIndex) { return n != 0 }
            if let r = tryDecodeReal(objectIndex: objectIndex) { return r != 0 }
            return nil
        }

        private func tryDecodeKeepAlive(objectIndex: UInt64) -> Bool? {
            if let b = tryDecodeBoolLike(objectIndex: objectIndex) { return b }
            guard let offset = objectOffset(for: objectIndex) else { return nil }
            let marker = bytes[offset]
            guard (marker & 0xF0) == 0xD0 else { return nil }
            guard let (pairCount, _) = readCount(at: offset, lowNibble: marker & 0x0F) else {
                return nil
            }
            return pairCount > 0
        }

        private func decodeProgramArguments(
            objectIndex: UInt64,
            into builder: inout FieldBuilder
        ) -> LaunchdPlistReadFailure? {
            guard let offset = objectOffset(for: objectIndex) else { return .malformed }
            let marker = bytes[offset]
            guard (marker & 0xF0) == 0xA0 else {
                // Last-write-wins: non-array ProgramArguments resets prior value.
                builder.programArguments = []
                builder.programArgumentCount = 0
                return nil
            }
            guard let (count, refsStart) = readCount(at: offset, lowNibble: marker & 0x0F),
                  let countInt = Int(exactly: count) else {
                return .malformed
            }

            builder.programArguments = []
            builder.programArgumentCount = countInt

            var decodedArg0 = false
            var invalidatedAllPolicy = false

            for i in 0..<countInt {
                guard let elemRef = readObjectRef(baseOffset: refsStart, index: i) else {
                    return .malformed
                }

                switch argumentPolicy {
                case .executableAndScriptPath:
                    if i == 0 {
                        switch decodeBinaryString(objectIndex: elemRef, maxBytes: nil) {
                        case .decoded(let arg0):
                            builder.programArguments.append(arg0)
                            decodedArg0 = true
                        case .wrongType, .exceedsByteLimit:
                            decodedArg0 = false
                        case .malformedEncoding:
                            return .malformed
                        }
                    } else if i == 1, decodedArg0 {
                        switch decodeBinaryStringIfPathPrefixed(objectIndex: elemRef) {
                        case .decoded(let arg1):
                            builder.programArguments.append(arg1)
                        case .wrongType, .exceedsByteLimit:
                            break
                        case .malformedEncoding:
                            return .malformed
                        }
                    } else {
                        // Never decode argv[1] if argv[0] was non-string, and never decode argv[2...].
                        break
                    }

                case .all(let maximumCount, let maximumBytesEach):
                    guard !invalidatedAllPolicy && i < maximumCount else {
                        break
                    }
                    switch decodeBinaryString(objectIndex: elemRef, maxBytes: max(0, maximumBytesEach)) {
                    case .decoded(let arg):
                        builder.programArguments.append(arg)
                    case .wrongType, .exceedsByteLimit:
                        builder.programArguments = []
                        invalidatedAllPolicy = true
                    case .malformedEncoding:
                        return .malformed
                    }
                }
            }
            return nil
        }
    }
}

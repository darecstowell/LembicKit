import Foundation

public struct AttachmentInfo: Sendable {
    public let mimeType: String?
    public let uti: String?
    public let transferName: String?
    /// `attachment.is_sticker`.
    public let isSticker: Bool
    /// A Genmoji's description (`attachment.emoji_image_short_description`).
    public let emojiDescription: String?
    /// `attachment.guid`, which the body's U+FFFC marks name.
    public let guid: String?
    /// `attachment.filename`: the path Messages stored, often with a leading `~`.
    public let filename: String?
    /// `attachment.total_bytes`, when Messages recorded a size.
    public let totalBytes: Int64?

    public init(
        mimeType: String?, uti: String?, transferName: String?, isSticker: Bool = false,
        emojiDescription: String? = nil, guid: String? = nil, filename: String? = nil,
        totalBytes: Int64? = nil
    ) {
        self.filename = filename
        self.totalBytes = totalBytes
        self.guid = guid
        self.mimeType = mimeType
        self.uti = uti
        self.transferName = transferName
        self.isSticker = isSticker
        self.emojiDescription = emojiDescription
    }

    /// Where the file is on this Mac, or nil when Messages stored no path. The
    /// file can be absent: Messages in iCloud keeps the row and removes the file.
    public var fileURL: URL? {
        guard let filename, !filename.isEmpty else { return nil }
        return URL(fileURLWithPath: NSString(string: filename).expandingTildeInPath)
    }

    /// Typed placeholder for this attachment, or nil to omit it.
    /// Rich-link previews are dropped because the URL is already in the text.
    public var placeholder: String? {
        if let tn = transferName, tn.hasSuffix(".pluginPayloadAttachment") {
            return nil
        }
        if let genmoji = emojiDescription?.trimmingCharacters(in: .whitespacesAndNewlines),
            !genmoji.isEmpty
        {
            return "[genmoji: \(genmoji.split(whereSeparator: \.isNewline).joined(separator: " "))]"
        }
        if isSticker { return "[sticker]" }
        let m = (mimeType ?? "").lowercased()
        let u = (uti ?? "").lowercased()
        let tn = (transferName ?? "").lowercased()
        if m.hasPrefix("image/gif") || u == "com.compuserve.gif" { return "[gif]" }
        if m.hasPrefix("image/")
            || ["heic", "jpeg", "png", "image", "camera"].contains(where: u.contains)
        {
            return "[photo]"
        }
        if m.hasPrefix("audio/") { return "[audio]" }
        if m.hasPrefix("video/")
            || ["quicktime", "movie", "video", "mpeg-4"].contains(where: u.contains)
                && !u.contains("audio")
        {
            return "[video]"
        }
        if m == "application/pdf" || u.contains("pdf") { return "[pdf]" }
        if u == "public.vlocation" || tn.hasSuffix(".loc.vcf") { return "[location]" }
        if m == "text/vcard" || u == "public.vcard" || tn.hasSuffix(".vcf") { return "[contact]" }
        if u.contains("audio") || u.contains("coreaudio") {
            return "[audio]"
        }
        return "[attachment]"
    }

    /// True when a body's transfer GUID names this attachment. Either side may
    /// carry an `at_<part>_` prefix.
    func matches(transferGUID: String) -> Bool {
        guard let guid, !guid.isEmpty else { return false }
        return guid == transferGUID || Self.bare(guid) == Self.bare(transferGUID)
    }

    private static func bare(_ guid: String) -> Substring {
        let parts = guid.split(separator: "_", maxSplits: 2, omittingEmptySubsequences: false)
        return parts.count == 3 && parts[0] == "at" && Int(parts[1]) != nil
            ? parts[2] : Substring(guid)
    }
}

extension MessageRecord {
    /// The attachments whose placeholder no redaction in `redactions` touches, in
    /// placeholder order. When a placeholder cannot be tied to its attachment, a
    /// redaction anywhere in the message hides them all.
    public func attachments(visibleUnder redactions: RedactionSet) -> [AttachmentInfo] {
        guard !attachments.isEmpty, let guid else { return attachments }
        let hidden = redactions.redactions(forGuid: guid)
        if hidden.isEmpty { return attachments }
        guard !hidden.contains(where: { $0.range == nil }),
            let tokens = placeholderRanges()
        else { return [] }
        return zip(attachments, tokens).compactMap { attachment, token in
            hidden.contains { $0.range.map { $0.overlaps(token) } ?? true } ? nil : attachment
        }
    }

    /// The UTF-16 range of each attachment's placeholder in `text`, or nil when
    /// the text does not hold exactly the placeholders of `attachments`.
    private func placeholderRanges() -> [Range<Int>]? {
        let ns = text as NSString
        var cursor = 0
        var ranges: [Range<Int>] = []
        for attachment in attachments {
            guard let placeholder = attachment.placeholder else { return nil }
            // A transcribed voice note reads `[audio: "words"]`.
            let stem = placeholder == "[audio]" ? "[audio" : placeholder
            let rest = NSRange(location: cursor, length: ns.length - cursor)
            let start = ns.range(of: stem, options: .literal, range: rest)
            guard start.location != NSNotFound else { return nil }
            var end = NSMaxRange(start)
            if stem != placeholder {
                let close = ns.range(
                    of: "]", options: .literal,
                    range: NSRange(location: end, length: ns.length - end))
                guard close.location != NSNotFound else { return nil }
                end = NSMaxRange(close)
            }
            ranges.append(start.location..<end)
            cursor = end
        }
        // A typed copy of a placeholder makes the pairing uncertain.
        for kind in Set(attachments.compactMap(\.placeholder)) {
            let wanted = attachments.count { $0.placeholder == kind }
            let stem = kind == "[audio]" ? "[audio" : kind
            if ns.components(separatedBy: stem).count - 1 != wanted { return nil }
        }
        return ranges
    }
}

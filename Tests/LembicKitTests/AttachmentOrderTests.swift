import Foundation
import Testing

@testable import LembicKit

// Each U+FFFC pairs with the attachment its transfer GUID names, not the next
// one in join order (lembickit.md F16).
@Suite("attachment order")
struct AttachmentOrderTests {
    private let photo = AttachmentInfo(
        mimeType: "image/jpeg", uti: "public.jpeg", transferName: "view.jpeg",
        guid: "at_1_PHOTO-GUID")
    private let pdf = AttachmentInfo(
        mimeType: "application/pdf", uti: "com.adobe.pdf", transferName: "lease.pdf",
        guid: "PDF-GUID")

    private func body(_ first: String, _ second: String) -> Data {
        let mark = "__kIMFileTransferGUIDAttributeName"
        return TypedStreamFixture.body([
            ("Lease: ", [:]), ("\u{FFFC}", [mark: first]), (" and the view: ", [:]),
            ("\u{FFFC}", [mark: second]),
        ])
    }

    private func render(_ blob: Data, _ attachments: [AttachmentInfo]) -> String {
        Extractor.renderText(
            attributedBody: blob, fallbackText: nil, balloonBundleID: nil,
            attachments: attachments
        ).text
    }

    @Test func guidBeatsJoinOrder() {
        #expect(
            render(body("at_0_PDF-GUID", "at_1_PHOTO-GUID"), [photo, pdf])
                == "Lease: [pdf] and the view: [photo]")
    }

    @Test func unknownGUIDFallsBackToOrder() {
        #expect(
            render(body("at_0_NOPE", "at_1_ALSO-NOPE"), [photo, pdf])
                == "Lease: [photo] and the view: [pdf]")
    }

    @Test func prefixesOnEitherSideMatch() {
        #expect(photo.matches(transferGUID: "PHOTO-GUID"))
        #expect(pdf.matches(transferGUID: "at_3_PDF-GUID"))
        #expect(!pdf.matches(transferGUID: "PHOTO-GUID"))
    }

    @Test func shownAttachmentsFollowThePlaceholders() {
        let preview = AttachmentInfo(
            mimeType: nil, uti: nil, transferName: "x.pluginPayloadAttachment")
        let shown = Extractor.renderText(
            attributedBody: body("at_0_PDF-GUID", "at_1_PHOTO-GUID"), fallbackText: nil,
            balloonBundleID: nil, attachments: [photo, preview, pdf]
        ).shown
        #expect(shown.map(\.transferName) == ["lease.pdf", "view.jpeg"])
    }

    @Test func fileURLExpandsTheHomeFolder() {
        let stored = AttachmentInfo(
            mimeType: "image/jpeg", uti: nil, transferName: "a.jpeg",
            filename: "~/Library/Messages/Attachments/a.jpeg")
        #expect(stored.fileURL?.path == NSHomeDirectory() + "/Library/Messages/Attachments/a.jpeg")
        #expect(photo.fileURL == nil)
    }

    private func record(_ text: String, _ attachments: [AttachmentInfo]) -> MessageRecord {
        MessageRecord(
            guid: "m", date: Date(timeIntervalSince1970: 0), speaker: "Them", isTarget: true,
            service: nil, text: text, hadAttachment: true, reactions: [],
            attachments: attachments)
    }

    private func visible(_ record: MessageRecord, hiding range: Range<Int>?) -> [String?] {
        var set = RedactionSet()
        set.add(Redaction(guid: "m", range: range))
        return record.attachments(visibleUnder: set).map(\.transferName)
    }

    @Test func aRedactedPlaceholderHidesOnlyItsAttachment() {
        let both = record("[photo] then [pdf]", [photo, pdf])
        #expect(visible(both, hiding: 0..<7) == ["lease.pdf"])
        #expect(visible(both, hiding: 8..<12) == ["view.jpeg", "lease.pdf"])
        #expect(visible(both, hiding: 5..<15) == [])
        #expect(visible(both, hiding: nil) == [])
        #expect(both.attachments(visibleUnder: RedactionSet()).count == 2)
    }

    @Test func aTypedPlaceholderHidesAllOnAnyRedaction() {
        let typed = record("I typed [photo] and sent [photo]", [photo])
        #expect(visible(typed, hiding: 0..<1) == [])
    }

    @Test func aTypedAudioPlaceholderHidesAllOnAnyRedaction() {
        let audio = AttachmentInfo(mimeType: "audio/amr", uti: nil, transferName: "note.amr")
        var set = RedactionSet()
        set.add(Redaction(guid: "m", range: 13..<20))
        let out = Export.preparedRedactedRecords(
            [record("[audio] then [audio]", [audio])], scope: Export.Scope(),
            redactions: set)
        #expect(out.first?.attachments.isEmpty == true)
    }

    @Test func preparedRecordsDropARedactedAttachment() {
        var set = RedactionSet()
        set.add(Redaction(guid: "m", range: 0..<7))
        let out = Export.preparedRedactedRecords(
            [record("[photo] then [pdf]", [photo, pdf])], scope: Export.Scope(),
            redactions: set)
        #expect(out.first?.text == "[redacted] then [pdf]")
        #expect(out.first?.attachments.map(\.transferName) == ["lease.pdf"])
    }
}

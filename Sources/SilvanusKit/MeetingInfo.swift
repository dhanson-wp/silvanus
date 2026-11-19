import Foundation

/// How a meeting was transcribed.
public struct ASRInfo: Codable, Equatable, Sendable {
    public var engine: String
    public var model: String
    public var processedAt: Date

    public init(engine: String, model: String, processedAt: Date) {
        self.engine = engine
        self.model = model
        self.processedAt = processedAt
    }

    enum CodingKeys: String, CodingKey {
        case engine, model
        case processedAt = "processed_at"
    }
}

/// The body of `meeting.json`: everything about a meeting that isn't prose.
public struct MeetingInfo: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    /// The recurring series this meeting belongs to. Names the folder on disk.
    /// Empty means "use the title".
    public var series: String
    public var start: Date
    public var end: Date?
    public var attendees: [String]
    /// The sidebar folder the person filed it in (not the folder on disk).
    public var folder: String?
    /// "silvanus" for meetings recorded here, "granola" for imported ones.
    public var source: String
    public var granolaID: String?
    /// The UUID in a Granola note's web link; ties an API note to its gap note.
    public var granolaUUID: String?
    /// Speaker key to display name.
    public var speakers: [String: String]
    /// Not Now on the Name speakers card: the card stays hidden for this meeting until speakers
    /// are found again. Absent from older files, which read as false.
    public var speakersReviewed: Bool
    /// A call voice with enough talk time has no name yet (`SpeakerReview.needsNames`): the
    /// sidebar marks the meeting. Kept here so the sidebar never reads a transcript.
    public var speakersNeedNames: Bool
    public var asr: ASRInfo?

    public init(id: String = UUID().uuidString.lowercased(), title: String, series: String = "",
                start: Date, end: Date? = nil, attendees: [String] = [], folder: String? = nil,
                source: String = "silvanus", granolaID: String? = nil, granolaUUID: String? = nil,
                speakers: [String: String] = [:], speakersReviewed: Bool = false, speakersNeedNames: Bool = false,
                asr: ASRInfo? = nil) {
        self.id = id
        self.title = title
        self.series = series
        self.start = start
        self.end = end
        self.attendees = attendees
        self.folder = folder
        self.source = source
        self.granolaID = granolaID
        self.granolaUUID = granolaUUID
        self.speakers = speakers
        self.speakersReviewed = speakersReviewed
        self.speakersNeedNames = speakersNeedNames
        self.asr = asr
    }

    enum CodingKeys: String, CodingKey {
        case id, title, series, start, end, attendees, folder, source, speakers, speakersReviewed, speakersNeedNames, asr
        case granolaID = "granola_id"
        case granolaUUID = "granola_uuid"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        series = try c.decode(String.self, forKey: .series)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decodeIfPresent(Date.self, forKey: .end)
        attendees = try c.decode([String].self, forKey: .attendees)
        folder = try c.decodeIfPresent(String.self, forKey: .folder)
        source = try c.decode(String.self, forKey: .source)
        granolaID = try c.decodeIfPresent(String.self, forKey: .granolaID)
        granolaUUID = try c.decodeIfPresent(String.self, forKey: .granolaUUID)
        speakers = try c.decode([String: String].self, forKey: .speakers)
        speakersReviewed = try c.decodeIfPresent(Bool.self, forKey: .speakersReviewed) ?? false
        speakersNeedNames = try c.decodeIfPresent(Bool.self, forKey: .speakersNeedNames) ?? false
        asr = try c.decodeIfPresent(ASRInfo.self, forKey: .asr)
    }

    /// The two speaker flags are written only when they're on, so most files never carry them.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(series, forKey: .series)
        try c.encode(start, forKey: .start)
        try c.encodeIfPresent(end, forKey: .end)
        try c.encode(attendees, forKey: .attendees)
        try c.encodeIfPresent(folder, forKey: .folder)
        try c.encode(source, forKey: .source)
        try c.encodeIfPresent(granolaID, forKey: .granolaID)
        try c.encodeIfPresent(granolaUUID, forKey: .granolaUUID)
        try c.encode(speakers, forKey: .speakers)
        if speakersReviewed { try c.encode(true, forKey: .speakersReviewed) }
        if speakersNeedNames { try c.encode(true, forKey: .speakersNeedNames) }
        try c.encodeIfPresent(asr, forKey: .asr)
    }

    static func encoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    static func decoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }
}

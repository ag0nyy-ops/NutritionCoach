import Foundation

/// The metadata keys HealthSync stamps on everything it writes.
public enum HealthSyncKey {
    /// Which of the four apps wrote it: `nutrition`, `liquid`, `workout` or `alarm`.
    public static let app = "HealthSyncApp"
    /// The app's own ID for the entry (a UUID string). Every sample of one entry carries the same ID.
    public static let entryID = "HealthSyncEntryID"
    /// The food or drink name. The HealthKit backend writes it as `HKMetadataKeyFoodType` (what the Health app shows) and reads it back here.
    public static let foodName = "HealthSyncFoodName"
    /// Optional workout title.
    public static let title = "HealthSyncTitle"
}

/// Builds the tag for one entry.
public enum SourceTag {
    /// Metadata for every sample of one entry: the app, the entry ID, and the app's older per-entry key so data already in Health
    /// and the apps' current import filters keep matching.
    public static func metadata(app: HealthApp, entryID: String, extra: [String: String] = [:]) -> [String: String] {
        var m = extra
        m[HealthSyncKey.app] = app.rawValue
        m[HealthSyncKey.entryID] = entryID
        m[app.legacyEntryKey] = entryID
        return m
    }

    /// The entry ID on a sample, from the new key or any app's older key.
    public static func entryID(in metadata: [String: String]) -> String? {
        if let id = metadata[HealthSyncKey.entryID] { return id }
        for app in HealthApp.allCases { if let id = metadata[app.legacyEntryKey] { return id } }
        return nil
    }
}

/// Where a sample came from.
public enum HealthOrigin: Hashable, Sendable {
    /// One of Jay's four apps: tagged by HealthSync, carrying an app's older key, or written by a known bundle ID.
    case app(HealthApp)
    /// Anything else: Apple Watch, iPhone, a scale, another food app.
    case other(SampleSource)
    /// A sample with no source (only mock data written without one).
    case unknown

    public static func of(metadata: [String: String], source: SampleSource?) -> HealthOrigin {
        if let raw = metadata[HealthSyncKey.app], let app = HealthApp(rawValue: raw) { return .app(app) }
        for app in HealthApp.allCases where metadata[app.legacyEntryKey] != nil { return .app(app) }
        if let source {
            if let app = HealthApp.app(forBundleID: source.bundleID) { return .app(app) }
            return .other(source)
        }
        return .unknown
    }

    public var app: HealthApp? {
        if case .app(let a) = self { return a }
        return nil
    }
}

public extension QuantitySample {
    var origin: HealthOrigin { .of(metadata: metadata, source: source) }
    var entryID: String? { SourceTag.entryID(in: metadata) }
}

public extension WorkoutSample {
    var origin: HealthOrigin { .of(metadata: metadata, source: source) }
    var entryID: String? { SourceTag.entryID(in: metadata) }
}

public extension SleepSample {
    var origin: HealthOrigin { .of(metadata: metadata, source: source) }
    var entryID: String? { SourceTag.entryID(in: metadata) }
}

/// Which writers a read should include.
public enum SourceFilter: Hashable, Sendable {
    /// Everything in Health.
    case all
    /// Everything except what the reading app wrote itself. This is how an import avoids pulling its own entries back in.
    case excludingOwn
    /// Everything except these apps.
    case excluding(Set<HealthApp>)
    /// Only these apps.
    case only(Set<HealthApp>)
    /// Only writers outside the four apps (Apple Watch, a scale, MyFitnessPal...).
    case outsideApps

    public func includes(_ origin: HealthOrigin, reader: HealthApp) -> Bool {
        switch self {
        case .all: return true
        case .excludingOwn: return origin.app != reader
        case .excluding(let apps): return origin.app.map { !apps.contains($0) } ?? true
        case .only(let apps): return origin.app.map { apps.contains($0) } ?? false
        case .outsideApps: return origin.app == nil
        }
    }
}

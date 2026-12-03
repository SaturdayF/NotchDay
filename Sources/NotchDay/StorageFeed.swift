import AppKit
import Foundation
import Observation

struct StoragePoint: Identifiable, Sendable, Equatable {
    let date: Date
    let used: Int64
    /// 0 表示原始采样，1 表示按自然日合并，大于 1 表示每 N 天合并为一个点。
    let bucketDays: Int

    var id: Date { date }
}

struct StorageSnapshot: Sendable, Equatable {
    let total: Int64
    let available: Int64

    var used: Int64 { max(0, total - available) }
}

enum StorageRange: Int, CaseIterable, Identifiable, Sendable {
    case day
    case week
    case month
    case quarter
    case halfYear
    case year
    case all

    var id: Self { self }

    var title: String {
        switch self {
        case .day: "1天"
        case .week: "7天"
        case .month: "1月"
        case .quarter: "3月"
        case .halfYear: "6月"
        case .year: "1年"
        case .all: "全部"
        }
    }

    /// nil 表示按已有记录的总跨度自适应。
    var span: TimeInterval? {
        switch self {
        case .day: 24 * 3600
        case .week: 7 * 86_400
        case .month: 30 * 86_400
        case .quarter: 90 * 86_400
        case .halfYear: 182 * 86_400
        case .year: 365 * 86_400
        case .all: nil
        }
    }

    var bucketDays: Int {
        switch self {
        case .day: 0
        case .week, .month: 1
        case .quarter: 3
        case .halfYear: 6
        case .year: 7
        case .all: 0
        }
    }

    var deltaTitle: String {
        switch self {
        case .day: "较 1 天前"
        case .week: "较 7 天前"
        case .month: "较 1 个月前"
        case .quarter: "较 3 个月前"
        case .halfYear: "较 6 个月前"
        case .year: "较 1 年前"
        case .all: "较记录起点"
        }
    }
}

enum StorageLog {
    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "NotchDay/Storage", directoryHint: .isDirectory)
    }

    static func prepare() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    static func readAll() -> [StoragePoint] {
        let fileManager = FileManager.default
        prepare()
        prune(fileManager)
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        let formatter = timestampFormatter()
        var points: [StoragePoint] = []
        for file in files where file.pathExtension == "csv" {
            if Task.isCancelled { return [] }
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                if let point = parse(line, formatter: formatter) { points.append(point) }
            }
        }
        return points.sorted { $0.date < $1.date }
    }

    // 只有最近一小时的记录会影响下次采样，跨月时才需要查上个月的文件。
    static func latestSample(since cutoff: Date, now: Date) -> Date? {
        let current = fileURL(for: now)
        let previous = fileURL(for: cutoff)
        let formatter = timestampFormatter()
        for url in current == previous ? [current] : [current, previous] {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n").reversed() {
                if let point = parse(line, formatter: formatter), point.date <= now {
                    if point.date >= cutoff { return point.date }
                    break
                }
            }
        }
        return nil
    }

    private static func parse(_ line: Substring, formatter: DateFormatter) -> StoragePoint? {
        let fields = line.split(separator: ",")
        guard fields.count >= 2, let used = Int64(fields[1].trimmingCharacters(in: .whitespaces)) else { return nil }
        // 兼容旧版 CSV 的本地时间，新记录带时区以便在切换时区后继续计时。
        let timestamp = String(fields[0])
        let date = timestamp.contains("T") ? try? Date(timestamp, strategy: .iso8601) : formatter.date(from: timestamp)
        guard let date else { return nil }
        return StoragePoint(date: date, used: used, bucketDays: 0)
    }

    static func append(date: Date, used: Int64, total: Int64) throws {
        let fileManager = FileManager.default
        prepare()
        let url = fileURL(for: date)
        if !fileManager.fileExists(atPath: url.path) {
            try "time,used_bytes,total_bytes\n".write(to: url, atomically: true, encoding: .utf8)
            prune(fileManager)
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        let line = "\(date.ISO8601Format()),\(used),\(total)\n"
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line.utf8))
    }

    static func fileURL(for date: Date) -> URL {
        directory.appending(path: "storage-\(monthKey(date)).csv")
    }

    private static func prune(_ fileManager: FileManager) {
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        let cutoff = Calendar.current.date(byAdding: .month, value: -13, to: Date()) ?? Date()
        let cutoffKey = monthKey(cutoff)
        for file in files where file.lastPathComponent.hasPrefix("storage-") {
            let key = file.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "storage-", with: "")
            if key < cutoffKey { try? fileManager.removeItem(at: file) }
        }
    }

    private static func monthKey(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    private static func timestampFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }
}

@MainActor
@Observable
final class StorageFeed {
    private(set) var snapshot: StorageSnapshot?
    private(set) var series: [StoragePoint] = []
    private(set) var seriesDate = Date()
    private(set) var comparison: (point: StoragePoint, title: String)?
    private(set) var range: StorageRange = .day

    private var rawPoints: [StoragePoint] = []
    private var availability: [StorageRange: Bool] = [:]
    private var lastSampleAt: Date?
    private var activation: Task<Void, Never>?
    private var cardVisible = false
    private var sampler: Task<Void, Never>?

    private static let sampleInterval: TimeInterval = 3600

    init() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.cardVisible, self.sampler != nil else { return }
                    self.refreshSnapshot()
                }
            }
        }
    }

    func isAvailable(_ range: StorageRange) -> Bool {
        availability[range] ?? false
    }

    /// 只要有任何记录，所有区间都可选。区间比记录长时按已有跨度显示，
    /// 不让用户因为「还没攒够一年」而点不动。
    private func recomputeAvailability() {
        let hasData = !rawPoints.isEmpty
        var map: [StorageRange: Bool] = [:]
        for range in StorageRange.allCases { map[range] = hasData }
        availability = map
    }

    func select(_ range: StorageRange) {
        guard isAvailable(range), range != self.range else { return }
        self.range = range
        rebuildSeries()
    }

    func activate() {
        guard !cardVisible else { return }
        cardVisible = true
        activation = Task { [weak self] in
            guard let self else { return }
            // 读历史期间若恰好写入了新样本，用包含新记录的结果刷新卡片。
            var before: Date?
            repeat {
                before = lastSampleAt
                await load()
            } while !Task.isCancelled && before != lastSampleAt
            guard !Task.isCancelled else { return }
            if sampler != nil { refreshSnapshot() }
            activation = nil
        }
    }

    func deactivate() {
        cardVisible = false
        activation?.cancel()
        activation = nil
        rawPoints = []
    }

    private func load() async {
        // 每次进入卡片都重读日志并按当前时间重算窗口，
        // 否则离开一段时间后再回来，图表还停在离开那一刻的区间。
        let read = Task.detached(priority: .utility) { StorageLog.readAll() }
        let points = await withTaskCancellationHandler {
            await read.value
        } onCancel: {
            read.cancel()
        }
        guard !Task.isCancelled else { return }
        rawPoints = points
        recomputeAvailability()
        clampRange()
        rebuildSeries()
    }

    func setDisplayAwake(_ awake: Bool) {
        if !awake {
            sampler?.cancel()
            sampler = nil
            return
        }
        guard sampler == nil else { return }
        sampler = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let now = Date()
                if lastSampleAt == nil {
                    lastSampleAt = StorageLog.latestSample(since: now.addingTimeInterval(-Self.sampleInterval), now: now)
                }
                let wait: TimeInterval
                if let lastSampleAt, (0..<Self.sampleInterval).contains(now.timeIntervalSince(lastSampleAt)) {
                    wait = lastSampleAt.addingTimeInterval(Self.sampleInterval).timeIntervalSince(now)
                } else {
                    // 容量或日志暂时不可用时稍后重试，避免循环查询。
                    wait = sample() ? Self.sampleInterval : 60
                }
                do { try await Task.sleep(for: .seconds(wait)) } catch { return }
            }
        }
    }

    private func sample() -> Bool {
        guard let snapshot = readSnapshot() else { return false }
        let now = Date()
        self.snapshot = snapshot
        do {
            try StorageLog.append(date: now, used: snapshot.used, total: snapshot.total)
        } catch { return false }
        lastSampleAt = now
        guard cardVisible, activation == nil else { return true }
        let point = StoragePoint(date: now, used: snapshot.used, bucketDays: 0)
        let index = rawPoints.last.map { $0.date > now } == true
            ? rawPoints.firstIndex { $0.date > now } ?? rawPoints.endIndex
            : rawPoints.endIndex
        rawPoints.insert(point, at: index)
        recomputeAvailability()
        clampRange()
        rebuildSeries()
        return true
    }

    private func refreshSnapshot() {
        guard let snapshot = readSnapshot() else { return }
        self.snapshot = snapshot
    }

    private func readSnapshot() -> StorageSnapshot? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return StorageSnapshot(total: Int64(total), available: available)
    }

    private func clampRange() {
        guard !isAvailable(range) else { return }
        // 优先回落到最短的可用区间，保持与默认视图接近的密度；
        // 全都不可用时保留「全部」，由卡片显示数据积累提示。
        range = StorageRange.allCases.first { isAvailable($0) } ?? .all
    }

    private func rebuildSeries() {
        seriesDate = Date()
        series = aggregate(range, now: seriesDate)
        guard range != .day, let first = rawPoints.first, first.date <= seriesDate else {
            comparison = nil
            return
        }
        if let span = range.span,
           let baseline = rawPoints.last(where: { seriesDate.timeIntervalSince($0.date) >= span }) {
            comparison = (baseline, range.deltaTitle)
        } else {
            comparison = (first, StorageRange.all.deltaTitle)
        }
    }

    /// 取区间内的原始采样，并给出分桶粒度。
    /// 记录跨度还不够长时按已有跨度自适应分桶：否则选了「1 年」却因为
    /// 只有三天记录被并成一个点，等于什么都看不到。
    private func window(_ range: StorageRange, now: Date) -> (points: ArraySlice<StoragePoint>, bucketDays: Int) {
        guard let first = rawPoints.first else { return ([], 0) }
        if range == .day {
            let start = now.addingTimeInterval(-86_400)
            let lower = rawPoints.lastIndex { $0.date < start }.map { $0 + 1 } ?? rawPoints.startIndex
            let recent = rawPoints[lower...].prefix { $0.date <= now }
            return (recent, 0)
        }
        let covered = now.timeIntervalSince(first.date)
        let span: TimeInterval
        let days: Int
        if let fixed = range.span, covered >= fixed - 86_400 {
            span = fixed
            days = max(1, range.bucketDays)
        } else {
            span = max(86_400, covered)
            days = max(1, Int((span / 86_400 / 50).rounded(.up)))
        }
        let start = now.addingTimeInterval(-span)
        return (rawPoints.drop(while: { $0.date < start }), days)
    }

    private func aggregate(_ range: StorageRange, now: Date) -> [StoragePoint] {
        let (points, days) = window(range, now: now)
        guard days != 0 else { return Array(points) }
        var result: [StoragePoint] = []
        var currentBucket: Int?
        for point in points {
            let key = bucket(point.date, days: days)
            let sample = StoragePoint(date: point.date, used: point.used, bucketDays: days)
            if key == currentBucket {
                result[result.count - 1] = sample
            } else {
                result.append(sample)
                currentBucket = key
            }
        }
        return result
    }

    private func bucket(_ date: Date, days: Int) -> Int {
        // 按本地自然日归并。直接拿时间戳除 86400 会以 UTC 零点分界，
        // 东八区会把早上 8 点当成新的一天，「每天最后一次采样」就取错了。
        let calendar = Calendar.current
        let base = calendar.startOfDay(for: Date(timeIntervalSince1970: 0))
        let day = calendar.dateComponents([.day], from: base, to: calendar.startOfDay(for: date)).day ?? 0
        return day / days
    }
}

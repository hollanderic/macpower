import Foundation
import SQLite3

public enum HistoryWindow: String, CaseIterable, Identifiable, Sendable {
    case oneMinute = "1m"
    case fifteenMinutes = "15m"
    case oneHour = "1h"
    case sixHours = "6h"
    case twentyFourHours = "24h"

    public var id: String { rawValue }

    public var seconds: TimeInterval {
        switch self {
        case .oneMinute: return 60
        case .fifteenMinutes: return 15 * 60
        case .oneHour: return 3600
        case .sixHours: return 6 * 3600
        case .twentyFourHours: return 24 * 3600
        }
    }

    public var title: String {
        switch self {
        case .oneMinute: return "Last 1 Min"
        case .fifteenMinutes: return "Last 15 Min"
        case .oneHour: return "Last 1 Hour"
        case .sixHours: return "Last 6 Hours"
        case .twentyFourHours: return "Last 24 Hours"
        }
    }

    /// Target max chart buckets for smooth rendering
    public var targetBuckets: Int {
        switch self {
        case .oneMinute: return 60
        case .fifteenMinutes: return 180
        case .oneHour: return 240
        case .sixHours: return 240
        case .twentyFourHours: return 288
        }
    }
}

public struct HistoricalPoint: Identifiable, Sendable {
    public let timestamp: Date
    public let totalWatts: Double
    public let dcInWatts: Double
    public let batteryNetWatts: Double
    public let cpuWatts: Double
    public let gpuWatts: Double
    public let dramWatts: Double
    public let socFabricWatts: Double
    public let displayWatts: Double
    public let ssdWatts: Double
    public let boardIOWatts: Double
    public let otherWatts: Double

    public var id: Double { timestamp.timeIntervalSince1970 }
}

public struct RailHistoryPoint: Identifiable, Sendable {
    public let timestamp: Date
    public let watts: Double
    public let volts: Double?
    public let amps: Double?

    public var id: Double { timestamp.timeIntervalSince1970 }
}

public struct ChannelStatistics: Sendable {
    public var sampleCount: Int = 0
    public var durationSeconds: Double = 0
    public var currentWatts: Double = 0
    public var minWatts: Double = 0
    public var avgWatts: Double = 0
    public var p95Watts: Double = 0
    public var maxWatts: Double = 0
    public var stdDevWatts: Double = 0
    public var energyWattHours: Double = 0

    // Subsystem energy shares (Wh) over the window
    public var cpuWh: Double = 0
    public var gpuWh: Double = 0
    public var displayWh: Double = 0
    public var dramSocWh: Double = 0
    public var ssdIOWh: Double = 0
    public var otherWh: Double = 0

    public init() {}
}

public final class PowerHistoryStore {
    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "com.macpower.sqlite", qos: .utility)
    public let databasePath: String
    private var insertCounter: Int = 0

    public init(customPath: String? = nil) {
        if let customPath {
            self.databasePath = customPath
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("MacPower", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.databasePath = dir.appendingPathComponent("power_history.sqlite").path
        }
        openAndMigrate()
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    private func openAndMigrate() {
        guard sqlite3_open_v2(databasePath, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            return
        }
        exec("""
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        CREATE TABLE IF NOT EXISTS samples (
            ts REAL PRIMARY KEY,
            total_w REAL NOT NULL,
            dcin_w REAL NOT NULL,
            batt_w REAL NOT NULL,
            cpu_w REAL NOT NULL,
            gpu_w REAL NOT NULL,
            dram_w REAL NOT NULL,
            soc_w REAL NOT NULL,
            disp_w REAL NOT NULL,
            ssd_w REAL NOT NULL,
            io_w REAL NOT NULL,
            other_w REAL NOT NULL,
            soc_pct REAL NOT NULL,
            on_ac INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS rail_samples (
            ts REAL NOT NULL,
            rail_key TEXT NOT NULL,
            watts REAL NOT NULL,
            volts REAL,
            amps REAL,
            PRIMARY KEY (rail_key, ts)
        ) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS idx_rail_ts ON rail_samples(ts);
        """)
    }

    private func exec(_ sql: String) {
        guard let db else { return }
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    public func record(_ snap: PowerSnapshot) {
        queue.async { [weak self] in
            guard let self, let db = self.db else { return }
            let ts = snap.timestamp.timeIntervalSince1970

            self.exec("BEGIN TRANSACTION;")

            let sqlSample = """
            INSERT OR REPLACE INTO samples
            (ts, total_w, dcin_w, batt_w, cpu_w, gpu_w, dram_w, soc_w, disp_w, ssd_w, io_w, other_w, soc_pct, on_ac)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sqlSample, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_double(stmt, 1, ts)
                sqlite3_bind_double(stmt, 2, snap.systemTotalWatts)
                sqlite3_bind_double(stmt, 3, snap.dcInWatts)
                sqlite3_bind_double(stmt, 4, snap.battery.batteryNetWatts)
                sqlite3_bind_double(stmt, 5, snap.cpuWatts)
                sqlite3_bind_double(stmt, 6, snap.gpuWatts)
                sqlite3_bind_double(stmt, 7, snap.dramWatts)
                sqlite3_bind_double(stmt, 8, snap.socFabricWatts)
                sqlite3_bind_double(stmt, 9, snap.displayWatts)
                sqlite3_bind_double(stmt, 10, snap.ssdWatts)
                sqlite3_bind_double(stmt, 11, snap.boardAndIOWatts)
                sqlite3_bind_double(stmt, 12, snap.residualOtherWatts)
                sqlite3_bind_double(stmt, 13, snap.battery.stateOfChargePercent)
                sqlite3_bind_int(stmt, 14, snap.battery.externalConnected ? 1 : 0)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)

            // Store rail history: every tick for active/non-cap rails, or every 5th tick for idle <1mW LDOs
            self.insertCounter += 1
            let storeAllIdleRails = (self.insertCounter % 5 == 1)
            let sqlRail = "INSERT OR REPLACE INTO rail_samples (ts, rail_key, watts, volts, amps) VALUES (?, ?, ?, ?, ?);"
            var rStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sqlRail, -1, &rStmt, nil) == SQLITE_OK {
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                for rail in snap.rails where !rail.isBudgetCap {
                    if !storeAllIdleRails && rail.watts < 0.002 { continue }
                    sqlite3_reset(rStmt)
                    sqlite3_clear_bindings(rStmt)
                    sqlite3_bind_double(rStmt, 1, ts)
                    sqlite3_bind_text(rStmt, 2, rail.key, -1, transient)
                    sqlite3_bind_double(rStmt, 3, rail.watts)
                    if let v = rail.volts { sqlite3_bind_double(rStmt, 4, v) } else { sqlite3_bind_null(rStmt, 4) }
                    if let a = rail.amps { sqlite3_bind_double(rStmt, 5, a) } else { sqlite3_bind_null(rStmt, 5) }
                    sqlite3_step(rStmt)
                }
            }
            sqlite3_finalize(rStmt)

            self.exec("COMMIT;")

            // Periodic retention pruning every 300 ticks (~5 min): keep 7 days of summary samples & 24h of fine rail_samples
            if self.insertCounter % 300 == 0 {
                let cutoffSummary = ts - (7 * 86400)
                let cutoffRails = ts - (24 * 3600)
                self.exec("DELETE FROM samples WHERE ts < \(cutoffSummary);")
                self.exec("DELETE FROM rail_samples WHERE ts < \(cutoffRails);")
            }
        }
    }

    public func fetchSummaryHistory(window: HistoryWindow) -> (points: [HistoricalPoint], stats: ChannelStatistics) {
        queue.sync {
            guard let db else { return ([], ChannelStatistics()) }
            let now = Date().timeIntervalSince1970
            let since = now - window.seconds

            var raw: [HistoricalPoint] = []
            let sql = """
            SELECT ts, total_w, dcin_w, batt_w, cpu_w, gpu_w, dram_w, soc_w, disp_w, ssd_w, io_w, other_w
            FROM samples
            WHERE ts >= ?
            ORDER BY ts ASC;
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_double(stmt, 1, since)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    raw.append(HistoricalPoint(
                        timestamp: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 0)),
                        totalWatts: sqlite3_column_double(stmt, 1),
                        dcInWatts: sqlite3_column_double(stmt, 2),
                        batteryNetWatts: sqlite3_column_double(stmt, 3),
                        cpuWatts: sqlite3_column_double(stmt, 4),
                        gpuWatts: sqlite3_column_double(stmt, 5),
                        dramWatts: sqlite3_column_double(stmt, 6),
                        socFabricWatts: sqlite3_column_double(stmt, 7),
                        displayWatts: sqlite3_column_double(stmt, 8),
                        ssdWatts: sqlite3_column_double(stmt, 9),
                        boardIOWatts: sqlite3_column_double(stmt, 10),
                        otherWatts: sqlite3_column_double(stmt, 11)
                    ))
                }
            }
            sqlite3_finalize(stmt)

            let stats = Self.computeStats(from: raw)
            let downsampled = Self.downsample(raw, targetBuckets: window.targetBuckets)
            return (downsampled, stats)
        }
    }

    public func fetchRailHistory(railKey: String, window: HistoryWindow) -> (points: [RailHistoryPoint], stats: ChannelStatistics) {
        queue.sync {
            guard let db else { return ([], ChannelStatistics()) }
            let now = Date().timeIntervalSince1970
            let since = now - window.seconds

            var raw: [RailHistoryPoint] = []
            let sql = """
            SELECT ts, watts, volts, amps
            FROM rail_samples
            WHERE rail_key = ? AND ts >= ?
            ORDER BY ts ASC;
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(stmt, 1, railKey, -1, transient)
                sqlite3_bind_double(stmt, 2, since)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let ts = sqlite3_column_double(stmt, 0)
                    let w = sqlite3_column_double(stmt, 1)
                    let v: Double? = sqlite3_column_type(stmt, 2) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, 2)
                    let a: Double? = sqlite3_column_type(stmt, 3) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, 3)
                    raw.append(RailHistoryPoint(timestamp: Date(timeIntervalSince1970: ts), watts: w, volts: v, amps: a))
                }
            }
            sqlite3_finalize(stmt)

            var st = ChannelStatistics()
            st.sampleCount = raw.count
            if !raw.isEmpty {
                let vals = raw.map(\.watts)
                let sorted = vals.sorted()
                st.currentWatts = raw.last!.watts
                st.minWatts = sorted.first ?? 0
                st.maxWatts = sorted.last ?? 0
                let sum = vals.reduce(0, +)
                st.avgWatts = sum / Double(vals.count)
                let p95Idx = min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))
                st.p95Watts = sorted[p95Idx]
                let variance = vals.reduce(0.0) { $0 + ($1 - st.avgWatts) * ($1 - st.avgWatts) } / Double(vals.count)
                st.stdDevWatts = sqrt(variance)

                if raw.count >= 2 {
                    st.durationSeconds = raw.last!.timestamp.timeIntervalSince(raw.first!.timestamp)
                    var wh = 0.0
                    for i in 1..<raw.count {
                        let dt = min(30.0, max(0.0, raw[i].timestamp.timeIntervalSince(raw[i - 1].timestamp)))
                        wh += 0.5 * (raw[i - 1].watts + raw[i].watts) * (dt / 3600.0)
                    }
                    st.energyWattHours = wh
                }
            }

            // Downsample rail points if needed
            guard raw.count > window.targetBuckets else { return (raw, st) }
            let step = Double(raw.count) / Double(window.targetBuckets)
            var buckets: [RailHistoryPoint] = []
            buckets.reserveCapacity(window.targetBuckets)
            var idx = 0.0
            while Int(idx) < raw.count {
                let start = Int(idx)
                let end = min(raw.count, max(start + 1, Int(idx + step)))
                let slice = raw[start..<end]
                let avgW = slice.map(\.watts).reduce(0, +) / Double(slice.count)
                let mid = slice[slice.startIndex + slice.count / 2]
                buckets.append(RailHistoryPoint(timestamp: mid.timestamp, watts: avgW, volts: mid.volts, amps: mid.amps))
                idx += step
            }
            return (buckets, st)
        }
    }

    public func exportCSV(window: HistoryWindow) -> String {
        let (pts, _) = fetchSummaryHistory(window: window)
        var lines = ["timestamp_iso8601,total_w,dcin_w,battery_net_w,cpu_w,gpu_w,dram_w,soc_fabric_w,display_w,ssd_w,board_io_w,other_w"]
        let fmt = ISO8601DateFormatter()
        for p in pts {
            lines.append(String(
                format: "%@,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f",
                fmt.string(from: p.timestamp),
                p.totalWatts, p.dcInWatts, p.batteryNetWatts,
                p.cpuWatts, p.gpuWatts, p.dramWatts, p.socFabricWatts,
                p.displayWatts, p.ssdWatts, p.boardIOWatts, p.otherWatts
            ))
        }
        return lines.joined(separator: "\n")
    }

    private static func computeStats(from raw: [HistoricalPoint]) -> ChannelStatistics {
        var st = ChannelStatistics()
        st.sampleCount = raw.count
        guard !raw.isEmpty else { return st }

        let totals = raw.map(\.totalWatts)
        let sorted = totals.sorted()
        st.currentWatts = raw.last!.totalWatts
        st.minWatts = sorted.first ?? 0
        st.maxWatts = sorted.last ?? 0
        st.avgWatts = totals.reduce(0, +) / Double(totals.count)
        let p95Idx = min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))
        st.p95Watts = sorted[p95Idx]
        let variance = totals.reduce(0.0) { $0 + ($1 - st.avgWatts) * ($1 - st.avgWatts) } / Double(totals.count)
        st.stdDevWatts = sqrt(variance)

        if raw.count >= 2 {
            st.durationSeconds = raw.last!.timestamp.timeIntervalSince(raw.first!.timestamp)
            for i in 1..<raw.count {
                // Clamp gap to 30s so system sleep intervals aren't integrated as active watts
                let dt = min(30.0, max(0.0, raw[i].timestamp.timeIntervalSince(raw[i - 1].timestamp)))
                let h = dt / 3600.0
                st.energyWattHours += 0.5 * (raw[i - 1].totalWatts + raw[i].totalWatts) * h
                st.cpuWh += 0.5 * (raw[i - 1].cpuWatts + raw[i].cpuWatts) * h
                st.gpuWh += 0.5 * (raw[i - 1].gpuWatts + raw[i].gpuWatts) * h
                st.displayWh += 0.5 * (raw[i - 1].displayWatts + raw[i].displayWatts) * h
                st.dramSocWh += 0.5 * ((raw[i - 1].dramWatts + raw[i - 1].socFabricWatts) + (raw[i].dramWatts + raw[i].socFabricWatts)) * h
                st.ssdIOWh += 0.5 * ((raw[i - 1].ssdWatts + raw[i - 1].boardIOWatts) + (raw[i].ssdWatts + raw[i].boardIOWatts)) * h
                st.otherWh += 0.5 * (raw[i - 1].otherWatts + raw[i].otherWatts) * h
            }
        }
        return st
    }

    private static func downsample(_ raw: [HistoricalPoint], targetBuckets: Int) -> [HistoricalPoint] {
        guard raw.count > targetBuckets, targetBuckets > 0 else { return raw }
        let step = Double(raw.count) / Double(targetBuckets)
        var out: [HistoricalPoint] = []
        out.reserveCapacity(targetBuckets)
        var idx = 0.0
        while Int(idx) < raw.count {
            let start = Int(idx)
            let end = min(raw.count, max(start + 1, Int(idx + step)))
            let slice = raw[start..<end]
            let n = Double(slice.count)
            let mid = slice[slice.startIndex + slice.count / 2]
            out.append(HistoricalPoint(
                timestamp: mid.timestamp,
                totalWatts: slice.reduce(0) { $0 + $1.totalWatts } / n,
                dcInWatts: slice.reduce(0) { $0 + $1.dcInWatts } / n,
                batteryNetWatts: slice.reduce(0) { $0 + $1.batteryNetWatts } / n,
                cpuWatts: slice.reduce(0) { $0 + $1.cpuWatts } / n,
                gpuWatts: slice.reduce(0) { $0 + $1.gpuWatts } / n,
                dramWatts: slice.reduce(0) { $0 + $1.dramWatts } / n,
                socFabricWatts: slice.reduce(0) { $0 + $1.socFabricWatts } / n,
                displayWatts: slice.reduce(0) { $0 + $1.displayWatts } / n,
                ssdWatts: slice.reduce(0) { $0 + $1.ssdWatts } / n,
                boardIOWatts: slice.reduce(0) { $0 + $1.boardIOWatts } / n,
                otherWatts: slice.reduce(0) { $0 + $1.otherWatts } / n
            ))
            idx += step
        }
        return out
    }
}

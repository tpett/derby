import DerbyCore
import Foundation
import GRDB
import Testing

@testable import DerbyStore

struct RoundTripTests {
    @Test func event() throws {
        try withStore { store in
            try store.database.write { db in
                var event = try #require(try EventRecord.fetchOne(db))
                event = EventRecord(
                    title: "Spring 2027", troopLine: "Troop 0000", logoFile: "logo.png",
                    date: at(1_800_000_000_000_001), checkinTime: at(1), racingTime: at(2),
                    awardsTime: nil)
                try event.update(db)
                #expect(try EventRecord.fetchOne(db) == event)
            }
        }
    }

    @Test func settingsWithEveryFieldChanged() throws {
        try withStore { store in
            var settings = Settings()
            settings.laneCount = 6
            settings.grouping = .separate
            settings.dropSlowest = false
            settings.weightLimit = Weight(hundredths: 499)
            settings.awardsPerLevel = 2
            settings.mergeBodyTypes = true
            settings.mergeLevels = true
            settings.openClassEnabled = false
            settings.championEnabled = false
            settings.finalistsPerLevel = 3
            settings.showPhotos = false
            settings.standingsTopN = 10
            settings.stageAndArm = true
            settings.autoShowResult = false
            settings.resultSeconds = 7
            settings.standingsSeconds = 9
            settings.backupFolder = "/Volumes/Backup"
            settings.cameraDevice = "Camera 1"
            let record = SettingsRecord(
                settings: settings, timerSettings: "{\"port\":\"x\"}", displaySettings: "{}")
            try store.database.write { db in
                try record.update(db)
                #expect(try SettingsRecord.fetchOne(db) == record)
            }
        }
    }

    @Test func settingsNilableFieldsRoundTripAsNil() throws {
        try withStore { store in
            try store.database.read { db in
                let fetched = try #require(try SettingsRecord.fetchOne(db))
                #expect(fetched.settings.standingsTopN == nil)
                #expect(fetched.settings.backupFolder == nil)
                #expect(fetched.timerSettings == nil)
            }
        }
    }

    @Test func levelAndEntry() throws {
        try withStore { store in
            try store.database.write { db in
                var level = LevelRecord(name: "Disabled", sortOrder: 50, enabled: false)
                try level.insert(db)
                let levelID = try #require(level.id)
                #expect(try LevelRecord.fetchOne(db, key: levelID) == level)

                var entry = EntryRecord(
                    racerName: "Sam Synthetic", carName: "Zoomer", carNumber: 7, levelID: LevelID(levelID),
                    class: .official, bodyType: .printed, checkedIn: true,
                    weight: Weight(hundredths: 487), inspection: .passed, overrideReady: true,
                    withdrawnAt: at(5), removedAt: at(6), removedReason: "duplicate")
                try entry.insert(db)
                let id = try #require(entry.id)
                #expect(try EntryRecord.fetchOne(db, key: id) == entry)
            }
        }
    }

    @Test func openEntryHasNoLevelAndDefaultsRoundTrip() throws {
        try withStore { store in
            try store.database.write { db in
                var entry = EntryRecord(
                    racerName: "Alex", carName: "Open One", carNumber: 100, levelID: nil,
                    class: .open, bodyType: .wood)
                try entry.insert(db)
                let fetched = try #require(try EntryRecord.fetchOne(db, key: entry.id))
                #expect(fetched == entry)
                #expect(fetched.levelID == nil)
                #expect(fetched.weight == nil)
                #expect(fetched.inspection == .none)
            }
        }
    }

    @Test func photo() throws {
        try withStore { store in
            try store.database.write { db in
                var entry = EntryRecord(
                    racerName: "A", carName: "B", carNumber: 1, levelID: nil, class: .open,
                    bodyType: .wood)
                try entry.insert(db)
                var photo = PhotoRecord(
                    entryID: try #require(entry.id), originalFile: "photos/1-original.jpg",
                    cropFile: "photos/1-4x3.jpg", takenAt: at(42))
                try photo.insert(db)
                #expect(try PhotoRecord.fetchOne(db, key: photo.id) == photo)
            }
        }
    }

    @Test func scheduleHeatLaneAndRuns() throws {
        try withStore { store in
            try store.database.write { db in
                var entry = EntryRecord(
                    racerName: "A", carName: "B", carNumber: 1, levelID: nil, class: .open,
                    bodyType: .wood)
                try entry.insert(db)
                let entryID = try #require(entry.id)

                var schedule = ScheduleRecord(
                    seed: UInt64.max, offsets: [0, 3, 5, 6], grouping: .mixed, createdAt: at(9))
                try schedule.insert(db)
                #expect(try ScheduleRecord.fetchOne(db, key: schedule.id) == schedule)

                var heat = HeatRecord(
                    stage: .championRunoff, groupKey: "all", round: 1, sequence: 3,
                    kind: .oneOff, counts: false, status: .voided, scheduleID: schedule.id)
                try heat.insert(db)
                let heatID = try #require(heat.id)
                #expect(try HeatRecord.fetchOne(db, key: heatID) == heat)

                let lane = HeatLaneRecord(heatID: heatID, lane: 2, entryID: entryID)
                try lane.insert(db)
                #expect(try HeatLaneRecord.fetchAll(db) == [lane])

                var finished = RunRecord(
                    heatID: heatID, attempt: 1, lane: 2, entryID: entryID, timeUs: 3_123_456,
                    outcome: .finished, source: .timer, acceptedAt: at(100))
                try finished.insert(db)
                var pending = RunRecord(
                    heatID: heatID, attempt: 2, lane: 2, entryID: entryID, timeUs: nil,
                    outcome: .jumpedRail, source: .manual, acceptedAt: nil)
                try pending.insert(db)
                #expect(try RunRecord.fetchOne(db, key: finished.id) == finished)
                let fetchedPending = try #require(try RunRecord.fetchOne(db, key: pending.id))
                #expect(fetchedPending == pending)
                #expect(fetchedPending.acceptedAt == nil)
            }
        }
    }

    @Test func largeTimesSurviveWithoutLoss() throws {
        try withStore { store in
            try store.database.write { db in
                var heat = HeatRecord(
                    stage: .main, groupKey: "g", round: 1, sequence: 1, kind: .scheduled,
                    counts: true, status: .queued, scheduleID: nil)
                try heat.insert(db)
                var entry = EntryRecord(
                    racerName: "A", carName: "B", carNumber: 1, levelID: nil, class: .open,
                    bodyType: .wood)
                try entry.insert(db)
                var run = RunRecord(
                    heatID: try #require(heat.id), attempt: 1, lane: 1,
                    entryID: try #require(entry.id), timeUs: Int(Int32.max) + 1,
                    outcome: .finished, source: .timer, acceptedAt: at(Int64.max))
                try run.insert(db)
                #expect(try RunRecord.fetchOne(db, key: run.id) == run)
            }
        }
    }

    @Test func judgeVoteAndRuling() throws {
        try withStore { store in
            try store.database.write { db in
                var entry = EntryRecord(
                    racerName: "A", carName: "B", carNumber: 1, levelID: nil, class: .open,
                    bodyType: .wood)
                try entry.insert(db)
                var judge = JudgeRecord(name: "Judge J", sortOrder: 1)
                try judge.insert(db)
                #expect(try JudgeRecord.fetchOne(db, key: judge.id) == judge)

                let levelID = try #require(try LevelRecord.fetchOne(db)?.id)
                var vote = VoteRecord(
                    judgeID: try #require(judge.id), award: "most_creative",
                    levelID: .value(LevelID(levelID)), bodyType: .all, entryID: try #require(entry.id))
                try vote.insert(db)
                #expect(try VoteRecord.fetchOne(db, key: vote.id) == vote)

                var ruling = AwardRulingRecord(
                    award: "most_creative", levelID: .all, bodyType: .value(.printed),
                    entryID: try #require(entry.id))
                try ruling.insert(db)
                #expect(try AwardRulingRecord.fetchOne(db, key: ruling.id) == ruling)
            }
        }
    }

    @Test func displayState() throws {
        try withStore { store in
            try store.database.write { db in
                let state = DisplayStateRecord(
                    scene: "standings", sceneParameters: "{\"level\":1}", manualHold: true)
                try state.update(db)
                #expect(try DisplayStateRecord.fetchOne(db) == state)
            }
        }
    }

    @Test func auditEntryAndTimerLog() throws {
        try withStore { store in
            try store.database.write { db in
                var audit = AuditEntryRecord(
                    at: at(1), command: "acceptHeat", groupID: "g-1", entity: "run", entityID: 4,
                    field: "time_us", old: "3000000", new: "3100000", reason: "typo")
                try audit.insert(db)
                var bare = AuditEntryRecord(
                    at: at(2), command: "acceptHeat", groupID: "g-1", entity: "heat",
                    entityID: nil, field: nil, old: nil, new: nil, reason: nil)
                try bare.insert(db)
                #expect(try AuditEntryRecord.fetchOne(db, key: audit.id) == audit)
                #expect(try AuditEntryRecord.fetchOne(db, key: bare.id) == bare)

                var log = TimerLogRecord(
                    at: at(3), direction: .rx, bytes: Data([0x00, 0xFF, 0x0D, 0x0A]))
                try log.insert(db)
                #expect(try TimerLogRecord.fetchOne(db, key: log.id) == log)
                var tx = TimerLogRecord(at: at(4), direction: .tx, bytes: Data())
                try tx.insert(db)
                #expect(try TimerLogRecord.fetchOne(db, key: tx.id) == tx)
            }
        }
    }

    @Test func timestampConvertsToDateWithoutLosingTheMicrosecond() throws {
        let ts = try #require(Timestamp(Date(timeIntervalSince1970: 1_700_000_000.123456)))
        #expect(ts.microsecondsSinceEpoch == 1_700_000_000_123_456)
        #expect(Timestamp(ts.date) == ts)
    }

    @Test func timestampRejectsDatesItCannotRepresent() {
        let unrepresentable = [
            Date(timeIntervalSince1970: .nan), Date(timeIntervalSince1970: .infinity),
            Date(timeIntervalSince1970: -.infinity), Date(timeIntervalSince1970: 9.3e12),
            Date(timeIntervalSince1970: -9.3e12), Timestamp(microsecondsSinceEpoch: .max).date,
        ]
        for date in unrepresentable { #expect(Timestamp(date) == nil) }
    }

    @Test func timestampAcceptsDatesNearTheLimits() throws {
        let high = try #require(Timestamp(Date(timeIntervalSince1970: 9.2e12)))
        let low = try #require(Timestamp(Date(timeIntervalSince1970: -9.2e12)))
        #expect(high.microsecondsSinceEpoch == 9_200_000_000_000_000_000)
        #expect(low.microsecondsSinceEpoch == -9_200_000_000_000_000_000)
    }
}

import GRDB

enum EventSchema {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: v1)
        }
        migrator.registerMigration("car-number-nullable") { db in
            try db.execute(sql: carNumberNullable)
        }
        migrator.registerMigration("welcome-times-text") { db in
            try db.execute(
                sql: """
                    ALTER TABLE event ADD COLUMN welcome_checkin TEXT;
                    ALTER TABLE event ADD COLUMN welcome_racing TEXT;
                    ALTER TABLE event ADD COLUMN welcome_awards TEXT;
                    """)
        }
        migrator.registerMigration("entry-discarded-jumped-rails") { db in
            try db.execute(
                sql: "ALTER TABLE entry ADD COLUMN discarded_jumped_rails INTEGER NOT NULL DEFAULT 0")
        }
        migrator.registerMigration("run-off-rounds") { db in
            try db.execute(sql: runOffRounds)
        }
        migrator.registerMigration("interrupted-heat-notice") { db in
            try db.execute(
                sql: """
                    CREATE TABLE interrupted_heat_notice (
                        id INTEGER PRIMARY KEY CHECK (id = 1),
                        heat_id INTEGER NOT NULL,
                        had_pending_result INTEGER NOT NULL
                    )
                    """)
        }
        return migrator
    }

    private static let runOffRounds = """
        CREATE TABLE run_off_round (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            method TEXT NOT NULL CHECK (method IN ('randomDraw', 'judgeChoice')),
            seed INTEGER,
            created_at INTEGER NOT NULL,
            CHECK (method <> 'randomDraw' OR seed IS NOT NULL)
        );

        CREATE TABLE run_off_round_entry (
            round_id INTEGER NOT NULL REFERENCES run_off_round (id),
            entry_id INTEGER NOT NULL REFERENCES entry (id),
            PRIMARY KEY (round_id, entry_id)
        );

        CREATE TABLE run_off_round_heat (
            round_id INTEGER NOT NULL REFERENCES run_off_round (id),
            heat_id INTEGER NOT NULL UNIQUE REFERENCES heat (id),
            PRIMARY KEY (round_id, heat_id)
        );
        """

    private static let v1 = """
        CREATE TABLE event (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            title TEXT NOT NULL DEFAULT '',
            troop_line TEXT,
            logo_file TEXT,
            date INTEGER,
            checkin_time INTEGER,
            racing_time INTEGER,
            awards_time INTEGER
        );

        CREATE TABLE settings (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            lane_count INTEGER NOT NULL CHECK (lane_count > 0),
            grouping TEXT NOT NULL CHECK (grouping IN ('separate', 'mixed')),
            drop_slowest INTEGER NOT NULL,
            weight_limit INTEGER NOT NULL CHECK (weight_limit >= 0),
            awards_per_level INTEGER NOT NULL,
            merge_body_types INTEGER NOT NULL,
            merge_levels INTEGER NOT NULL,
            open_class_enabled INTEGER NOT NULL,
            champion_enabled INTEGER NOT NULL,
            finalists_per_level INTEGER NOT NULL,
            show_photos INTEGER NOT NULL,
            standings_top_n INTEGER,
            stage_and_arm INTEGER NOT NULL,
            auto_show_result INTEGER NOT NULL,
            result_seconds INTEGER NOT NULL,
            standings_seconds INTEGER NOT NULL,
            backup_folder TEXT,
            camera_device TEXT,
            timer_settings TEXT,
            display_settings TEXT
        );

        CREATE TABLE level (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            sort_order INTEGER NOT NULL,
            enabled INTEGER NOT NULL
        );

        CREATE TABLE entry (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            racer_name TEXT NOT NULL,
            car_name TEXT NOT NULL,
            car_number INTEGER NOT NULL UNIQUE,
            level_id INTEGER REFERENCES level (id),
            class TEXT NOT NULL CHECK (class IN ('official', 'open')),
            body_type TEXT NOT NULL CHECK (body_type IN ('wood', 'printed')),
            checked_in INTEGER NOT NULL DEFAULT 0,
            weight INTEGER CHECK (weight IS NULL OR weight >= 0),
            inspection TEXT NOT NULL DEFAULT 'none' CHECK (inspection IN ('none', 'passed', 'failed')),
            override_ready INTEGER NOT NULL DEFAULT 0,
            withdrawn_at INTEGER,
            removed_at INTEGER,
            removed_reason TEXT,
            CHECK (class = 'open' OR level_id IS NOT NULL)
        );

        CREATE TABLE photo (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            entry_id INTEGER NOT NULL REFERENCES entry (id),
            original_file TEXT NOT NULL,
            crop_file TEXT,
            taken_at INTEGER
        );

        CREATE TABLE schedule (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            seed INTEGER NOT NULL,
            offsets TEXT NOT NULL,
            grouping TEXT NOT NULL CHECK (grouping IN ('separate', 'mixed')),
            created_at INTEGER NOT NULL
        );

        CREATE TABLE heat (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            stage TEXT NOT NULL CHECK (stage IN ('main', 'runoff', 'champion', 'champion_runoff')),
            group_key TEXT NOT NULL,
            round INTEGER NOT NULL DEFAULT 1 CHECK (round = 1),
            sequence INTEGER NOT NULL,
            kind TEXT NOT NULL CHECK (kind IN ('scheduled', 'one_off')),
            counts INTEGER NOT NULL,
            status TEXT NOT NULL CHECK (status IN ('queued', 'staged', 'armed', 'running', 'done', 'voided')),
            schedule_id INTEGER REFERENCES schedule (id)
        );
        CREATE INDEX heat_sequence ON heat (sequence);

        CREATE TABLE heat_lane (
            heat_id INTEGER NOT NULL REFERENCES heat (id),
            lane INTEGER NOT NULL CHECK (lane > 0),
            entry_id INTEGER NOT NULL REFERENCES entry (id),
            PRIMARY KEY (heat_id, lane),
            UNIQUE (heat_id, entry_id)
        );

        CREATE TABLE run (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            heat_id INTEGER NOT NULL REFERENCES heat (id),
            attempt INTEGER NOT NULL,
            lane INTEGER NOT NULL CHECK (lane > 0),
            entry_id INTEGER NOT NULL REFERENCES entry (id),
            time_us INTEGER CHECK (time_us IS NULL OR time_us >= 0),
            outcome TEXT NOT NULL CHECK (outcome IN ('finished', 'dnf', 'jumped_rail', 'disabled')),
            source TEXT NOT NULL CHECK (source IN ('timer', 'manual')),
            accepted_at INTEGER,
            CHECK (time_us IS NULL OR outcome = 'finished'),
            UNIQUE (heat_id, attempt, lane)
        );
        CREATE INDEX run_entry ON run (entry_id);

        CREATE TABLE judge (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            sort_order INTEGER NOT NULL
        );

        CREATE TABLE vote (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            judge_id INTEGER NOT NULL REFERENCES judge (id),
            award TEXT NOT NULL,
            level_id TEXT NOT NULL CHECK (level_id = 'all' OR (level_id <> '' AND level_id NOT GLOB '*[^0-9]*')),
            body_type TEXT NOT NULL CHECK (body_type IN ('all', 'wood', 'printed')),
            entry_id INTEGER NOT NULL REFERENCES entry (id),
            UNIQUE (judge_id, award, level_id, body_type)
        );

        CREATE TABLE award_ruling (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            award TEXT NOT NULL,
            level_id TEXT NOT NULL CHECK (level_id = 'all' OR (level_id <> '' AND level_id NOT GLOB '*[^0-9]*')),
            body_type TEXT NOT NULL CHECK (body_type IN ('all', 'wood', 'printed')),
            entry_id INTEGER NOT NULL REFERENCES entry (id),
            UNIQUE (award, level_id, body_type)
        );

        CREATE TABLE display_state (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            scene TEXT NOT NULL,
            scene_parameters TEXT,
            manual_hold INTEGER NOT NULL DEFAULT 0
        );

        CREATE TABLE audit_entry (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            at INTEGER NOT NULL,
            command TEXT NOT NULL,
            group_id TEXT NOT NULL,
            entity TEXT NOT NULL,
            entity_id INTEGER,
            field TEXT,
            old TEXT,
            new TEXT,
            reason TEXT
        );
        CREATE INDEX audit_entry_group ON audit_entry (group_id);

        CREATE TABLE timer_log (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            at INTEGER NOT NULL,
            direction TEXT NOT NULL CHECK (direction IN ('tx', 'rx')),
            bytes BLOB NOT NULL
        );
        """
}

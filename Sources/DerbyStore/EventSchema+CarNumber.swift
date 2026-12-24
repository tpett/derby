extension EventSchema {
    /// SQLite cannot drop NOT NULL in place, so the table is rebuilt. The migrator runs this with
    /// foreign keys off and checks them again before it commits.
    static let carNumberNullable = """
        CREATE TABLE entry_rebuilt (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            racer_name TEXT NOT NULL,
            car_name TEXT NOT NULL,
            car_number INTEGER UNIQUE CHECK (car_number IS NULL OR car_number >= 1),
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
        INSERT INTO entry_rebuilt
            (id, racer_name, car_name, car_number, level_id, class, body_type, checked_in, weight,
             inspection, override_ready, withdrawn_at, removed_at, removed_reason)
            SELECT id, racer_name, car_name, car_number, level_id, class, body_type, checked_in, weight,
             inspection, override_ready, withdrawn_at, removed_at, removed_reason
            FROM entry;
        DROP TABLE entry;
        ALTER TABLE entry_rebuilt RENAME TO entry;
        """
}

enum LibrarySchema {
    static let v1Migration = """
    CREATE TABLE captureSession (
        id TEXT PRIMARY KEY NOT NULL,
        state TEXT NOT NULL
            CHECK (state IN ('active', 'paused', 'ended')),
        startedAt DATETIME NOT NULL,
        pausedAt DATETIME,
        endedAt DATETIME
    );

    CREATE TABLE page (
        id TEXT PRIMARY KEY NOT NULL,
        sessionID TEXT NOT NULL
            REFERENCES captureSession(id) ON DELETE RESTRICT,
        captureSequence INTEGER NOT NULL
            CHECK (captureSequence >= 0),
        capturedAt DATETIME NOT NULL,
        UNIQUE (sessionID, captureSequence)
    );

    CREATE TABLE artifact (
        id TEXT PRIMARY KEY NOT NULL,
        pageID TEXT NOT NULL
            REFERENCES page(id) ON DELETE RESTRICT,
        kind TEXT NOT NULL CHECK (
            kind IN (
                'original',
                'documentDetection',
                'segmentationMask',
                'documentGeometry',
                'correctedImage',
                'ocrDocument',
                'markdown',
                'markdownSourceMap'
            )
        ),
        outputRole TEXT NOT NULL CHECK (length(outputRole) > 0),
        schemaVersion INTEGER NOT NULL CHECK (schemaVersion > 0),
        relativePath TEXT NOT NULL UNIQUE,
        sha256 TEXT NOT NULL CHECK (
            length(sha256) = 64
            AND sha256 NOT GLOB '*[^0-9a-f]*'
        ),
        byteCount INTEGER NOT NULL CHECK (byteCount > 0),
        uniformTypeIdentifier TEXT NOT NULL
            CHECK (length(uniformTypeIdentifier) > 0),
        createdAt DATETIME NOT NULL,
        producerJobID TEXT CHECK (producerJobID IS NULL),
        qualityState TEXT NOT NULL
            CHECK (qualityState IN ('accepted', 'needsReview', 'stale'))
    );

    CREATE UNIQUE INDEX artifact_original_page
        ON artifact(pageID)
        WHERE kind = 'original';

    CREATE TABLE pendingFileCommit (
        commitGroupID TEXT NOT NULL,
        artifactID TEXT NOT NULL,
        sessionID TEXT NOT NULL
            REFERENCES captureSession(id) ON DELETE RESTRICT,
        pageID TEXT NOT NULL,
        captureSequence INTEGER NOT NULL
            CHECK (captureSequence >= 0),
        capturedAt DATETIME NOT NULL,
        stagingRelativePath TEXT NOT NULL UNIQUE,
        finalRelativePath TEXT NOT NULL UNIQUE,
        sha256 TEXT NOT NULL CHECK (
            length(sha256) = 64
            AND sha256 NOT GLOB '*[^0-9a-f]*'
        ),
        byteCount INTEGER NOT NULL CHECK (byteCount > 0),
        uniformTypeIdentifier TEXT NOT NULL
            CHECK (length(uniformTypeIdentifier) > 0),
        createdAt DATETIME NOT NULL,
        operation TEXT NOT NULL CHECK (operation = 'createOriginal'),
        artifactSchemaVersion INTEGER NOT NULL
            CHECK (artifactSchemaVersion = 1),
        outputRole TEXT NOT NULL CHECK (outputRole = 'original'),
        PRIMARY KEY (commitGroupID, artifactID),
        UNIQUE (artifactID),
        UNIQUE (sessionID, captureSequence)
    );
    """
}

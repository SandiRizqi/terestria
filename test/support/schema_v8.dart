/// Skema DB Terestria v8 (rilis 4.5.x), dibekukan untuk test upgrade ke v9
/// (tasks/spec-locimap-port.md P4). Jangan diubah: ini isi HP pengguna saat ini.
const schemaV8 = [
  '''CREATE TABLE projects (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    description TEXT,
    geometryType TEXT NOT NULL,
    formFields TEXT NOT NULL,
    createdAt INTEGER NOT NULL,
    updatedAt INTEGER NOT NULL,
    isSynced INTEGER DEFAULT 0,
    syncedAt INTEGER,
    createdBy TEXT,
    collectors TEXT DEFAULT '[]',
    minAccuracy REAL,
    uniqueFields TEXT DEFAULT '[]'
  )''',
  '''CREATE TABLE geo_data (
    id TEXT PRIMARY KEY,
    projectId TEXT NOT NULL,
    formData TEXT NOT NULL,
    points TEXT NOT NULL,
    createdAt INTEGER NOT NULL,
    updatedAt INTEGER NOT NULL,
    isSynced INTEGER DEFAULT 0,
    syncedAt INTEGER,
    collectedBy TEXT NOT NULL,
    serverUpdatedAt INTEGER,
    lastSyncError TEXT,
    style TEXT,
    FOREIGN KEY (projectId) REFERENCES projects(id) ON DELETE CASCADE
  )''',
  'CREATE INDEX idx_geo_data_projectId ON geo_data(projectId)',
  'CREATE INDEX idx_geo_data_createdAt ON geo_data(createdAt)',
  'CREATE INDEX idx_geo_data_isSynced ON geo_data(isSynced)',
  'CREATE INDEX idx_projects_isSynced ON projects(isSynced)',
  '''CREATE TABLE notifications (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    data TEXT,
    receivedAt INTEGER NOT NULL,
    isRead INTEGER DEFAULT 0
  )''',
  'CREATE INDEX idx_notifications_receivedAt ON notifications(receivedAt)',
  'CREATE INDEX idx_notifications_isRead ON notifications(isRead)',
  '''CREATE TABLE tracking_sessions (
    projectId TEXT PRIMARY KEY,
    projectJson TEXT NOT NULL,
    startedAt INTEGER NOT NULL,
    paused INTEGER NOT NULL DEFAULT 0,
    updatedAt INTEGER NOT NULL,
    provider TEXT NOT NULL DEFAULT 'phone'
  )''',
  '''CREATE TABLE tracking_session_points (
    projectId TEXT NOT NULL,
    seq INTEGER NOT NULL,
    point TEXT NOT NULL,
    PRIMARY KEY (projectId, seq)
  )''',
  'CREATE INDEX idx_tsp_project_seq ON tracking_session_points(projectId, seq)',
  '''CREATE TABLE sync_conflicts (
    geoDataId TEXT PRIMARY KEY,
    projectId TEXT NOT NULL,
    serverJson TEXT NOT NULL,
    detectedAt INTEGER NOT NULL
  )''',
];

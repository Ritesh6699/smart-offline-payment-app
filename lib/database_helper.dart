import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('campus_wallet.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    return await openDatabase(
      path,
      version: 3, // Bumped to version 3 to apply schema changes safely
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE s_transaction (
        sr INTEGER PRIMARY KEY AUTOINCREMENT,
        s_id TEXT NOT NULL,
        v_id TEXT,
        tran_id TEXT NOT NULL,
        amt REAL NOT NULL,
        bal REAL NOT NULL,
        type TEXT NOT NULL,
        hash TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        is_synced INTEGER DEFAULT 0 
      )
    ''');
    await db.execute('''
      CREATE TABLE v_transaction (
        sr INTEGER PRIMARY KEY AUTOINCREMENT,
        v_id TEXT NOT NULL,
        s_id TEXT NOT NULL,
        tran_id TEXT NOT NULL,
        amt REAL NOT NULL,
        bal REAL NOT NULL,
        hash TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        is_synced INTEGER DEFAULT 0,
        is_settled INTEGER DEFAULT 0
      )
    ''');
  }

  Future _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE v_transaction (
          sr INTEGER PRIMARY KEY AUTOINCREMENT,
          v_id TEXT NOT NULL,
          s_id TEXT NOT NULL,
          tran_id TEXT NOT NULL,
          amt REAL NOT NULL,
          bal REAL NOT NULL,
          hash TEXT NOT NULL,
          timestamp TEXT NOT NULL,
          is_synced INTEGER DEFAULT 0,
          is_settled INTEGER DEFAULT 0
        )
      ''');
    }
    if (oldVersion < 3) {
      // Safely add the is_settled column to existing databases
      try {
        await db.execute(
          'ALTER TABLE v_transaction ADD COLUMN is_settled INTEGER DEFAULT 0',
        );
      } catch (e) {
        // Column might already exist, catch the error quietly
      }
    }
  }

  // ==========================================
  // STUDENT METHODS
  // ==========================================
  Future<void> insertTransaction(Map<String, dynamic> transaction) async {
    final db = await instance.database;
    await db.insert('s_transaction', transaction);
  }

  Future<List<Map<String, dynamic>>> fetchTransactions(String studentId) async {
    final db = await instance.database;
    return await db.query(
      's_transaction',
      where: 's_id = ?',
      whereArgs: [studentId],
      orderBy: 'timestamp DESC',
    );
  }

  Future<double> calculateLocalBalance(
    String studentId,
    double initialOnlineBalance,
  ) async {
    final db = await instance.database;
    // 🚨 FIX: Only sum transactions that are STILL OFFLINE (is_synced = 0)
    final result = await db.rawQuery(
      'SELECT SUM(amt) as total FROM s_transaction WHERE s_id = ? AND is_synced = 0',
      [studentId],
    );
    double localChanges = (result.first['total'] as num?)?.toDouble() ?? 0.0;
    return initialOnlineBalance + localChanges;
  }

  // ==========================================
  // VENDOR METHODS
  // ==========================================
  Future<void> insertVendorTransaction(Map<String, dynamic> transaction) async {
    final db = await instance.database;
    await db.insert('v_transaction', transaction);
  }

  Future<List<Map<String, dynamic>>> fetchVendorTransactions(
    String vendorId,
  ) async {
    final db = await instance.database;
    return await db.query(
      'v_transaction',
      where: 'v_id = ?',
      whereArgs: [vendorId],
      orderBy: 'timestamp DESC',
    );
  }

  Future<double> calculateVendorBalance(
    String vendorId,
    double initialOnlineBalance,
  ) async {
    final db = await instance.database;
    // 🚨 FIX: Only sum transactions that are STILL OFFLINE (is_synced = 0)
    final result = await db.rawQuery(
      'SELECT SUM(amt) as total FROM v_transaction WHERE v_id = ? AND is_synced = 0',
      [vendorId],
    );
    double localChanges = (result.first['total'] as num?)?.toDouble() ?? 0.0;
    return initialOnlineBalance + localChanges;
  }
}

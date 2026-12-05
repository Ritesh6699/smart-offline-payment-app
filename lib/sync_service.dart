import 'package:cloud_firestore/cloud_firestore.dart';
import 'database_helper.dart';

class SyncService {
  static bool _isSyncing = false;

  static Future<void> syncOfflineData() async {
    if (_isSyncing) return;
    _isSyncing = true;

    try {
      final db = await DatabaseHelper.instance.database;
      final firestore = FirebaseFirestore.instance;

      // 1. Sync Student Transactions
      final offlineStudentTxns = await db.query(
        's_transaction',
        where: 'is_synced = ?',
        whereArgs: [0],
      );
      for (var txn in offlineStudentTxns) {
        await firestore
            .collection('s_transactions')
            .doc(txn['tran_id'].toString())
            .set(txn);

        // 🚨 FIX: Safely convert the Object to a strict Double number
        double amount = (txn['amt'] as num).toDouble();

        await firestore.collection('users').doc(txn['s_id'].toString()).update({
          'bal': FieldValue.increment(amount),
        });

        await db.update(
          's_transaction',
          {'is_synced': 1},
          where: 'tran_id = ?',
          whereArgs: [txn['tran_id']],
        );
      }

      // 2. Sync Vendor Transactions
      final offlineVendorTxns = await db.query(
        'v_transaction',
        where: 'is_synced = ?',
        whereArgs: [0],
      );
      for (var txn in offlineVendorTxns) {
        await firestore
            .collection('v_transactions')
            .doc(txn['tran_id'].toString())
            .set(txn);

        // 🚨 FIX: Safely convert the Object to a strict Double number
        double amount = (txn['amt'] as num).toDouble();

        await firestore.collection('users').doc(txn['v_id'].toString()).update({
          'bal': FieldValue.increment(amount),
        });

        await db.update(
          'v_transaction',
          {'is_synced': 1},
          where: 'tran_id = ?',
          whereArgs: [txn['tran_id']],
        );
      }
      print("✅ Auto-Sync Complete & Cloud Balances Updated");
    } catch (e) {
      print("❌ Auto-Sync Failed: $e");
    } finally {
      _isSyncing = false;
    }
  }
}

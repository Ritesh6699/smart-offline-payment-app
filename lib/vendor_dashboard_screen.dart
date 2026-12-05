import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:audioplayers/audioplayers.dart';

import 'database_helper.dart';
import 'role_selection_screen.dart';
import 'sync_service.dart';

class VendorDashboardScreen extends StatefulWidget {
  final String vendorName;
  final String vendorId;
  final double initialBalance;

  const VendorDashboardScreen({
    super.key,
    required this.vendorName,
    required this.vendorId,
    required this.initialBalance,
  });

  @override
  State<VendorDashboardScreen> createState() => VendorDashboardScreenState();
}

class VendorDashboardScreenState extends State<VendorDashboardScreen> {
  static const Color vendorColor = Color(0xFF10B981);

  double _currentBalance = 0.0;
  List<Map<String, dynamic>> _transactions = [];
  bool _isProcessingScan = false;

  final AudioPlayer _audioPlayer = AudioPlayer();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  @override
  void initState() {
    super.initState();
    _currentBalance = widget.initialBalance;
    requestPermissions();
    _loadOfflineData();
    setupAutoSync();

    _audioPlayer.setAudioContext(
      AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: true,
          usageType: AndroidUsageType.media,
          contentType: AndroidContentType.music,
        ),
      ),
    );
  }

  Future<void> requestPermissions() async {
    await Permission.camera.request();
  }

  void setupAutoSync() {
    SyncService.syncOfflineData();
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      if (results.contains(ConnectivityResult.wifi) ||
          results.contains(ConnectivityResult.mobile)) {
        SyncService.syncOfflineData();
      }
    });
  }

  Future<void> _loadOfflineData() async {
    final txns = await DatabaseHelper.instance.fetchVendorTransactions(
      widget.vendorId,
    );
    final updatedBalance = await DatabaseHelper.instance.calculateVendorBalance(
      widget.vendorId,
      widget.initialBalance,
    );

    setState(() {
      _transactions = txns;
      _currentBalance = updatedBalance;
    });
  }

  String _createHash(String input) {
    String secretKey = "CampusWallet_SecureKey_2026";
    return sha256.convert(utf8.encode("$input|$secretKey")).toString();
  }

  Future<void> handleLogout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    if (!context.mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (context) => const RoleSelectionScreen()),
      (route) => false,
    );
  }

  List<FlSpot> getWeeklyChartData() {
    Map<int, double> dailyTotals = {0: 0, 1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0};
    DateTime startOfToday = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );

    for (var txn in _transactions) {
      DateTime txnDay = DateTime.parse(txn['timestamp']);
      int diff = startOfToday
          .difference(DateTime(txnDay.year, txnDay.month, txnDay.day))
          .inDays;
      if (diff >= 0 && diff < 7) {
        dailyTotals[6 - diff] =
            dailyTotals[6 - diff]! + (txn['amt'] as num).toDouble();
      }
    }
    return dailyTotals.entries
        .map((e) => FlSpot(e.key.toDouble(), e.value))
        .toList();
  }

  void _openScanner() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: MobileScanner(
            onDetect: (capture) async {
              if (_isProcessingScan ||
                  capture.barcodes.isEmpty ||
                  capture.barcodes.first.rawValue == null)
                return;

              setState(() {
                _isProcessingScan = true;
              });
              Navigator.pop(context);

              await _processStudentPayment(capture.barcodes.first.rawValue!);

              setState(() {
                _isProcessingScan = false;
              });
            },
          ),
        );
      },
    );
  }

  Future<void> _processStudentPayment(String qrCodeData) async {
    try {
      Map<String, dynamic> data;
      try {
        data = jsonDecode(qrCodeData);
      } catch (e) {
        _showErrorDialog(
          "QR Format Error",
          "This is not a valid Campus Wallet QR code.",
        );
        return;
      }

      String sId = data['studentId'] ?? 'Unknown';
      String txnId = data['txnId'] ?? '';
      double amt = (data['amount'] as num?)?.toDouble() ?? 0.0;
      String timestamp = data['timestamp'] ?? '';
      String hash = data['hash'] ?? '';

      try {
        DateTime qrTime = DateTime.parse(timestamp);
        int secondsDifference = DateTime.now().difference(qrTime).inSeconds;

        // Expiry verification logic (30 seconds)
        if (secondsDifference > 30 || secondsDifference < -5) {
          _showErrorDialog(
            "QR Expired",
            "This QR code has expired for security reasons. Please ask the student to show the newly generated QR code on their screen.",
          );
          return;
        }
      } catch (e) {
        _showErrorDialog(
          "Time Error",
          "Failed to parse the QR code time data.",
        );
        return;
      }

      String expectedHash = _createHash("$sId|$txnId|$amt|$timestamp");
      if (expectedHash != hash) {
        _showErrorDialog(
          "Security Alert",
          "Transaction rejected! Security signature mismatch.",
        );
        return;
      }

      try {
        await _audioPlayer.play(AssetSource('beep.mp3'));
        await Future.delayed(const Duration(milliseconds: 1500));
      } catch (e) {
        print("Audio failed: $e");
      }

      try {
        await DatabaseHelper.instance.insertVendorTransaction({
          'v_id': widget.vendorId,
          's_id': sId,
          'tran_id': txnId,
          'amt': amt,
          'bal': _currentBalance + amt,
          'hash': hash,
          'timestamp': timestamp,
          'is_synced': 0,
          'is_settled': 0,
        });
      } catch (dbError) {
        _showErrorDialog("Database Crash", "Failed to save to local memory.");
        return;
      }

      _loadOfflineData();
      SyncService.syncOfflineData();

      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Text(
              "Payment Received!",
              style: TextStyle(color: vendorColor, fontWeight: FontWeight.bold),
            ),
            content: Text(
              "Successfully collected ₹$amt from student $sId.",
              style: const TextStyle(fontSize: 16),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: vendorColor,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(context),
                child: const Text("Done"),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      _showErrorDialog("Critical Error", "An unknown error occurred:\n$e");
    }
  }

  void _showErrorDialog(String title, String message) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.red,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Close", style: TextStyle(color: Colors.grey)),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _audioPlayer.dispose();
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Vendor Portal',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: vendorColor,
                      ),
                    ),
                    TextButton(
                      onPressed: handleLogout,
                      child: const Text(
                        'Logout',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  widget.vendorName,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text('ID: ${widget.vendorId}'),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: vendorColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: vendorColor),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'Collected Balance',
                        style: TextStyle(color: Colors.grey),
                      ),
                      Text(
                        '₹${_currentBalance.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.bold,
                          color: vendorColor,
                        ),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton.icon(
                        onPressed: _openScanner,
                        icon: const Icon(Icons.qr_code_scanner),
                        label: const Text('Receive Payment'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: vendorColor,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 50),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Sales (Last 7 Days)',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                Container(
                  height: 220,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(top: 16),
                  child: LineChart(
                    LineChartData(
                      lineBarsData: [
                        LineChartBarData(
                          spots: getWeeklyChartData(),
                          color: vendorColor,
                          barWidth: 3,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Recent Sales',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                _transactions.isEmpty
                    ? const Center(child: Text("No sales."))
                    : ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _transactions.length,
                        itemBuilder: (context, index) {
                          final txn = _transactions[index];
                          return Card(
                            child: ListTile(
                              title: Row(
                                children: [
                                  Text('From ${txn['s_id']} '),
                                  if (txn['is_synced'] == 1)
                                    const Icon(
                                      Icons.cloud_done,
                                      size: 16,
                                      color: Colors.blue,
                                    ),
                                ],
                              ),
                              subtitle: Text("ID: ${txn['tran_id']}"),
                              trailing: Text(
                                "+₹${txn['amt']}",
                                style: const TextStyle(
                                  color: vendorColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

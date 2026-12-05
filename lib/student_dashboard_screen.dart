import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:noise_meter/noise_meter.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import 'database_helper.dart';
import 'role_selection_screen.dart';
import 'sync_service.dart';

class StudentDashboardScreen extends StatefulWidget {
  final String studentName;
  final String rollNumber;
  final double initialBalance;

  const StudentDashboardScreen({
    super.key,
    required this.studentName,
    required this.rollNumber,
    required this.initialBalance,
  });

  @override
  State<StudentDashboardScreen> createState() => StudentDashboardScreenState();
}

class StudentDashboardScreenState extends State<StudentDashboardScreen> {
  static const Color primaryTeal = Color(0xFF21808D);
  static const Color studentColor = Color(0xFF3B82F6);

  double onlineBalance = 0.0;
  double currentTotalBalance = 0.0;
  List<Map<String, dynamic>> transactions = [];

  NoiseMeter? noiseMeter;
  StreamSubscription<NoiseReading>? noiseSubscription;
  StreamSubscription<List<ConnectivityResult>>? connectivitySubscription;
  StreamSubscription<DocumentSnapshot>? cloudBalanceSubscription;

  @override
  void initState() {
    super.initState();
    onlineBalance = widget.initialBalance;
    currentTotalBalance = widget.initialBalance;
    _requestPermissions();
    setupAutoSync();
    setupLiveCloudListener();
    loadOfflineData();
  }

  Future<void> _requestPermissions() async {
    await Permission.microphone.request();
  }

  void setupLiveCloudListener() {
    cloudBalanceSubscription = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.rollNumber)
        .snapshots()
        .listen((docSnap) async {
          if (docSnap.exists) {
            // --- RACE CONDITION FIX ---
            // Wait 1.5 seconds for SyncService to mark local SQLite txns as "Synced"
            // before we pull the new cloud balance, preventing double-deductions!
            await Future.delayed(const Duration(milliseconds: 1500));

            if (!mounted) return;
            setState(() {
              onlineBalance =
                  (docSnap.data()?['bal'] as num?)?.toDouble() ?? 0.0;
            });
            loadOfflineData();
          }
        });
  }

  void setupAutoSync() {
    SyncService.syncOfflineData();
    connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      if (results.contains(ConnectivityResult.wifi) ||
          results.contains(ConnectivityResult.mobile)) {
        SyncService.syncOfflineData();
      }
    });
  }

  Future<void> loadOfflineData() async {
    final txns = await DatabaseHelper.instance.fetchTransactions(
      widget.rollNumber,
    );
    final updatedBalance = await DatabaseHelper.instance.calculateLocalBalance(
      widget.rollNumber,
      onlineBalance,
    );

    setState(() {
      transactions = txns;
      currentTotalBalance = updatedBalance;
    });

    if (currentTotalBalance < 0 && mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const Text(
              "ACCOUNT LOCKED",
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
            ),
            content: Text(
              "Your account is in overdraft (₹${currentTotalBalance.toStringAsFixed(0)}).\n\n"
              "You cannot make any offline payments until you clear your pending dues at the Admin desk.",
            ),
          ),
        ),
      );
    }
  }

  String createHash(String input) {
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

  void openPaySheet() {
    if (currentTotalBalance <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Insufficient Funds! Please recharge your wallet."),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final TextEditingController amountCtrl = TextEditingController();
    String qrData = "";
    bool isListening = false;
    int beepCount = 0;
    DateTime? firstBeepTime;
    Timer? dynamicQrTimer;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
                left: 24,
                right: 24,
                top: 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "Pay Vendor",
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 20),
                  if (qrData.isEmpty) ...[
                    TextField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: "Enter Amount (₹)",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryTeal,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 50),
                      ),
                      onPressed: () async {
                        double amount = double.tryParse(amountCtrl.text) ?? 0;
                        if (amount <= 0 || amount > currentTotalBalance) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text("Invalid or insufficient balance!"),
                              backgroundColor: Colors.red,
                            ),
                          );
                          return;
                        }

                        String txnId =
                            "TXN_PAY_${const Uuid().v4().substring(0, 8)}";

                        void refreshQR() {
                          String timestamp = DateTime.now().toIso8601String();
                          String hash = createHash(
                            "${widget.rollNumber}|$txnId|$amount|$timestamp",
                          );

                          setModalState(() {
                            qrData = jsonEncode({
                              "studentId": widget.rollNumber,
                              "txnId": txnId,
                              "amount": amount,
                              "timestamp": timestamp,
                              "hash": hash,
                            });
                          });
                        }

                        refreshQR();
                        isListening = true;

                        dynamicQrTimer = Timer.periodic(
                          const Duration(seconds: 15),
                          (timer) {
                            refreshQR();
                          },
                        );

                        try {
                          noiseMeter = NoiseMeter();
                          noiseSubscription = noiseMeter!.noise.listen((
                            reading,
                          ) {
                            if (!isListening) return;

                            // 75 Decibels trigger
                            if (reading.meanDecibel > 75) {
                              DateTime now = DateTime.now();
                              if (beepCount == 0) firstBeepTime = now;
                              beepCount++;

                              if (beepCount >= 3) {
                                Duration diff = now.difference(firstBeepTime!);
                                if (diff.inMilliseconds <= 3000) {
                                  isListening = false;
                                  noiseSubscription?.cancel();
                                  dynamicQrTimer?.cancel();

                                  Map<String, dynamic> finalData = jsonDecode(
                                    qrData,
                                  );
                                  double safeAmount =
                                      (finalData['amount'] as num).toDouble();

                                  finalizePayment(
                                    txnId,
                                    safeAmount,
                                    finalData['hash'],
                                    finalData['timestamp'],
                                  );

                                  Navigator.pop(context);
                                } else {
                                  beepCount = 0;
                                }
                              }
                            }
                          });
                        } catch (e) {
                          print("Microphone error: $e");
                        }
                      },
                      child: const Text(
                        "Generate Payment QR",
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ] else ...[
                    GestureDetector(
                      onDoubleTap: () {
                        // Double tap to bypass microphone for presentations
                        isListening = false;
                        noiseSubscription?.cancel();
                        dynamicQrTimer?.cancel();

                        Map<String, dynamic> finalData = jsonDecode(qrData);
                        double safeAmount = (finalData['amount'] as num)
                            .toDouble();

                        finalizePayment(
                          finalData['txnId'],
                          safeAmount,
                          finalData['hash'],
                          finalData['timestamp'],
                        );
                        Navigator.pop(context);
                      },
                      child: QrImageView(data: qrData, size: 280),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "QR Code updates automatically for security.",
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      "Listening for Vendor Confirmation (3 Beeps)...\n(Hint: Double-tap the QR code to bypass)",
                      style: TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                  ],
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      noiseSubscription?.cancel();
      dynamicQrTimer?.cancel();
    });
  }

  Future<void> finalizePayment(
    String txnId,
    double amount,
    String hash,
    String timestamp,
  ) async {
    await DatabaseHelper.instance.insertTransaction({
      's_id': widget.rollNumber,
      'v_id': 'Vendor',
      'tran_id': txnId,
      'amt': -amount,
      'bal': currentTotalBalance - amount,
      'type': 'payment',
      'hash': hash,
      'timestamp': timestamp,
      'is_synced': 0,
    });

    // 1. Instantly update screen
    loadOfflineData();

    // 2. Push to Firebase
    SyncService.syncOfflineData();

    // 3. --- RACE CONDITION FIX ---
    // Force the screen to refresh one more time 2 seconds later to ensure
    // it perfectly aligns with whatever changes SyncService made to SQLite.
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) loadOfflineData();
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Payment Successful!"),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  @override
  void dispose() {
    noiseSubscription?.cancel();
    connectivitySubscription?.cancel();
    cloudBalanceSubscription?.cancel();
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
                      'Campus Wallet',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: studentColor,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: handleLogout,
                      icon: const Icon(Icons.logout, size: 18),
                      label: const Text('Logout'),
                      style: TextButton.styleFrom(
                        backgroundColor: Colors.red.withOpacity(0.1),
                        foregroundColor: Colors.red,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  'Welcome, ${widget.studentName}',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text('Roll: ${widget.rollNumber}'),
                const SizedBox(height: 24),

                Container(
                  padding: const EdgeInsets.all(32),
                  decoration: BoxDecoration(
                    color: studentColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: studentColor),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'Total Available Balance',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '₹${currentTotalBalance.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 48,
                          fontWeight: FontWeight.bold,
                          color: studentColor,
                        ),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton.icon(
                        onPressed: openPaySheet,
                        icon: const Icon(Icons.qr_code, size: 24),
                        label: const Text(
                          'Pay Vendor',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryTeal,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 56),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),
                const Text(
                  'Recent Offline Payments',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),

                transactions.isEmpty
                    ? const Center(child: Text("No offline payments made yet."))
                    : ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: transactions.length,
                        itemBuilder: (context, index) {
                          final txn = transactions[index];
                          bool isRecharge = txn['type'] == 'recharge';
                          bool isForcedRecovery =
                              txn['type'] == 'FORCED RECOVERY (Missed Beep)';
                          bool isDeduction = (txn['amt'] as num).toDouble() < 0;

                          return Card(
                            color: isForcedRecovery
                                ? Colors.red.shade50
                                : Colors.white,
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: isForcedRecovery
                                    ? Colors.red
                                    : (isRecharge
                                          ? Colors.green.withOpacity(0.2)
                                          : Colors.orange.withOpacity(0.2)),
                                child: Icon(
                                  isForcedRecovery
                                      ? Icons.warning_amber_rounded
                                      : (isRecharge
                                            ? Icons.account_balance_wallet
                                            : Icons.shopping_cart),
                                  color: isForcedRecovery
                                      ? Colors.white
                                      : (isRecharge
                                            ? Colors.green
                                            : Colors.orange),
                                ),
                              ),
                              title: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      isForcedRecovery
                                          ? 'SYSTEM RECOVERY'
                                          : (isRecharge
                                                ? 'Offline Recharge'
                                                : 'Payment to Vendor'),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: isForcedRecovery
                                            ? Colors.red
                                            : Colors.black,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                  if (txn['is_synced'] == 1)
                                    const Icon(
                                      Icons.cloud_done,
                                      size: 16,
                                      color: Colors.blue,
                                    ),
                                ],
                              ),
                              subtitle: Text(
                                isForcedRecovery
                                    ? "Missed Audio Sync. Deducted by Admin."
                                    : "ID: ${txn['tran_id']}",
                                style: TextStyle(
                                  color: isForcedRecovery
                                      ? Colors.red.shade700
                                      : Colors.grey,
                                ),
                              ),
                              trailing: Text(
                                "${isDeduction ? '' : '+'}₹${txn['amt']}",
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: isForcedRecovery
                                      ? Colors.red
                                      : (isDeduction
                                            ? Colors.orange
                                            : Colors.green),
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

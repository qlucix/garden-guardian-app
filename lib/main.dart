import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const SmartBinApp());
}

class SmartBinApp extends StatelessWidget {
  const SmartBinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Bin Dashboard',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueAccent),
        useMaterial3: true,
      ),
      home: const DashboardScreen(),
    );
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // ⚠️ CHANGE THIS TO YOUR ACTUAL ESP32 IP ADDRESS!
  final String esp32IP = "192.168.1.100";

  String _statusMessage = "Connecting...";
  int _sortedItems = 0;
  String _lastItem = "None";
  bool _isServoMoving = false;
  Timer? _pollingTimer;

  @override
  void initState() {
    super.initState();
    // Ask the ESP32 for its data every 2 seconds
    _pollingTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      _fetchStatus();
    });
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    super.dispose();
  }

  // --- GET LIVE STATS FROM ESP32 ---
  Future<void> _fetchStatus() async {
    try {
      final response = await http.get(Uri.parse("http://$esp32IP/status")).timeout(const Duration(seconds: 2));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          _statusMessage = "Online & Monitoring";
          _sortedItems = data['sorted'];
          _lastItem = data['last_item'];
          _isServoMoving = data['moving'];
        });
      }
    } catch (e) {
      setState(() {
        _statusMessage = "Disconnected. Check WiFi/IP.";
      });
    }
  }

  // --- SEND MANUAL COMMAND TO ESP32 ---
  Future<void> _moveServoManually() async {
    setState(() {
      _isServoMoving = true;
    });

    try {
      await http.get(Uri.parse("http://$esp32IP/trigger")).timeout(const Duration(seconds: 3));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("⚙️ Manual override sent to servo!")),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("⚠️ Failed to reach ESP32.")),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Bin Dashboard', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.blueAccent.shade700,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Status Card
            Card(
              color: _statusMessage.contains("Online") ? Colors.green.shade50 : Colors.red.shade50,
              child: ListTile(
                leading: Icon(
                  _statusMessage.contains("Online") ? Icons.wifi : Icons.wifi_off,
                  color: _statusMessage.contains("Online") ? Colors.green : Colors.red,
                  size: 32,
                ),
                title: const Text("Bin Connection Status", style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(_statusMessage),
              ),
            ),
            const SizedBox(height: 16),

            // Large Stats Display
            Card(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  children: [
                    const Icon(Icons.recycling, size: 48, color: Colors.blueAccent),
                    const SizedBox(height: 16),
                    const Text('Total Items Sorted', style: TextStyle(fontSize: 18)),
                    Text('$_sortedItems', style: const TextStyle(fontSize: 56, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    Text('Last Sorted: ${_lastItem.toUpperCase()}', style: const TextStyle(fontSize: 18, color: Colors.grey)),
                    const SizedBox(height: 16),
                    // Servo Status Indicator
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                            _isServoMoving ? Icons.sync : Icons.check_circle,
                            color: _isServoMoving ? Colors.orange : Colors.green
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _isServoMoving ? "Servo is moving..." : "Servo is ready",
                          style: TextStyle(
                              color: _isServoMoving ? Colors.orange : Colors.green,
                              fontWeight: FontWeight.bold
                          ),
                        ),
                      ],
                    )
                  ],
                ),
              ),
            ),

            const Spacer(),

            // Manual Override Button
            ElevatedButton.icon(
              onPressed: _moveServoManually,
              icon: const Icon(Icons.precision_manufacturing, size: 28),
              label: const Text("MANUAL OVERRIDE: TEST SERVO"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade700,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 20),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
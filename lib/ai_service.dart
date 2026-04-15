import 'package:flutter/foundation.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:firebase_database/firebase_database.dart';
import 'package:http/http.dart' as http;

class AIService {
  Interpreter? _interpreter;

  // --- A messenger function to tell the UI when a cat is seen ---
  Function(double confidence)? onCatDetected;

  // ==========================================
  // --- FALSE POSITIVE DEBOUNCE LOGIC ---
  // ==========================================
  int _consecutiveCatFrames = 0;
  final int _requiredFrames = 2;
  // ==========================================

  // 1. WAKE UP THE AI
  Future<void> loadModel() async {
    try {
      _interpreter = await Interpreter.fromAsset('assets/ml/posa_yolo_float32.tflite');

      var inputShape = _interpreter!.getInputTensor(0).shape;
      var outputShape = _interpreter!.getOutputTensor(0).shape;

      debugPrint('✅ AI Model loaded!');
      debugPrint('➡️ Expected Input: $inputShape');
      debugPrint('⬅️ Expected Output: $outputShape');

    } catch (e) {
      debugPrint('❌ Failed to load AI Model: $e');
    }
  }

  // 2. ANALYZE A FRAME FROM YOUR CAMERA
  Future<void> detectCat(Uint8List jpegBytes) async {
    if (_interpreter == null) return;

    // Step A: Decode the image
    img.Image? originalImage = img.decodeImage(jpegBytes);
    if (originalImage == null) return;

    // Step B: Resize the image to fit the AI's expected input (usually 640x640)
    var inputShape = _interpreter!.getInputTensor(0).shape;
    int height = inputShape[1];
    int width = inputShape[2];

    img.Image resizedImage = img.copyResize(originalImage, width: width, height: height);

    // Step C: Convert image to Float32 multidimensional array [1, height, width, 3]
    var inputBuffer = List.filled(1 * height * width * 3, 0.0).reshape([1, height, width, 3]);

    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        var pixel = resizedImage.getPixelSafe(x, y);
        // Normalize 0-255 to 0.0-1.0
        inputBuffer[0][y][x][0] = pixel.r / 255.0;
        inputBuffer[0][y][x][1] = pixel.g / 255.0;
        inputBuffer[0][y][x][2] = pixel.b / 255.0;
      }
    }

    // Step D: Prepare YOLO Output Container (YOLO uses a single output tensor)
    var outputTensor = _interpreter!.getOutputTensor(0);
    var outputShape = outputTensor.shape;

    // Create a correctly shaped list to catch the output
    var outputBuffer = List.filled(outputShape.reduce((a, b) => a * b), 0.0).reshape(outputShape);

    try {
      // Step E: Run the AI!
      _interpreter!.run(inputBuffer, outputBuffer);

      // Step F: Parse the YOLO Output Grid to find the highest cat probability
      double highestScore = 0.0;
      int dim1 = outputShape[1];
      int dim2 = outputShape[2];

      // Dynamic parsing (Supports both YOLOv8 and YOLOv5 formats)
      if (dim1 < dim2) {
        // YOLOv8 Format: [1, 5, 8400]
        // Row 0-3 are Box Coordinates, Row 4 is Class 0 (Cat) confidence
        for (int i = 0; i < dim2; i++) {
          double score = outputBuffer[0][4][i];
          if (score > highestScore) highestScore = score;
        }
      } else {
        // YOLOv5/v7 Format: [1, 25200, 5/6]
        for (int i = 0; i < dim1; i++) {
          if (dim2 == 5) {
            // 0-3: Box, 4: Class 0 Conf
            double score = outputBuffer[0][i][4];
            if (score > highestScore) highestScore = score;
          } else if (dim2 >= 6) {
            // 0-3: Box, 4: Objectness, 5: Class 0 Conf
            double obj = outputBuffer[0][i][4];
            double cls = outputBuffer[0][i][5];
            double score = obj * cls;
            if (score > highestScore) highestScore = score;
          }
        }
      }

      // ===============================================================
      debugPrint("👀 AI SEES CAT AT: ${(highestScore * 100).toStringAsFixed(1)}%");
      // ===============================================================

      // Step G: Trigger Logic
      if (highestScore > 0.60) {
        _consecutiveCatFrames++;
        debugPrint("🐈 Potential Cat seen! Frame count: $_consecutiveCatFrames/$_requiredFrames");

        if (_consecutiveCatFrames >= _requiredFrames) {
          debugPrint("🚨 CONFIRMED CAT DETECTED! 🚨");

          // 1. Trigger UI
          onCatDetected?.call(highestScore);

          // 2. Trigger Firebase
          DatabaseReference dbRef = FirebaseDatabase.instance.ref();
          dbRef.child("devices").child("sprinkler").set({
            "status": "ON",
            "timestamp": DateTime.now().toIso8601String(),
          });
          debugPrint("💦 Signal sent to Firebase!");

          // 3. Fire local ESP32
          try {
            debugPrint("🔫 Firing the physical water pump!");
            String currentEsp32IP = "172.20.10.5";
            var url = Uri.parse("http://$currentEsp32IP:8080/ON");
            await http.get(url).timeout(const Duration(seconds: 5));
            debugPrint("✅ App successfully reached the ESP32!");
          } catch (e) {
            debugPrint("⚠️ Could not reach ESP32 Sprinkler port: $e");
          }

          _consecutiveCatFrames = 0; // Reset after firing
        }
      } else {
        _consecutiveCatFrames = 0; // Reset if confidence drops
      }

    } catch (e) {
      debugPrint("AI processing error: $e");
    }
  }
}
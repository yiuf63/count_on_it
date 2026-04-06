import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:speech_to_text/speech_recognition_result.dart';

class VoiceInputService {
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isInitialized = false;
  bool _isListening = false;
  final Dio _httpClient = Dio();

  static Future<bool> isAvailable() async {
    final speech = stt.SpeechToText();
    return await speech.initialize();
  }

  Future<bool> initialize() async {
    if (_isInitialized) return true;
    _isInitialized = await _speech.initialize(
      onError: (error) {
        debugPrint('Speech error: $error');
        _isListening = false;
      },
      onStatus: (status) {
        debugPrint('Speech status: $status');
        if (status == 'done' || status == 'notListening') {
          _isListening = false;
        }
      },
    );
    return _isInitialized;
  }

  bool get isListening => _isListening;

  Future<void> startListening({
    required Function(String) onResult,
    String localeId = 'zh_CN',
  }) async {
    if (!_isInitialized) {
      final ok = await initialize();
      if (!ok) return;
    }
    if (_isListening) return;

    _isListening = true;
    _speech.listen(
      onResult: (SpeechRecognitionResult result) {
        if (result.finalResult) {
          _isListening = false;
          onResult(result.recognizedWords);
        }
      },
      localeId: localeId,
      listenFor: const Duration(seconds: 30),
      pauseFor: const Duration(seconds: 3),
    );
  }

  void stopListening() {
    _speech.stop();
    _isListening = false;
  }

  Future<String?> transcribeCloud(String audioBase64, String apiKey) async {
    try {
      final response = await _httpClient.post(
        'https://api.openai.com/v1/audio/transcriptions',
        data: FormData.fromMap({
          'file': MultipartFile.fromString(audioBase64),
          'model': 'whisper-1',
        }),
        options: Options(
          headers: {'Authorization': 'Bearer $apiKey'},
          contentType: 'multipart/form-data',
        ),
      );
      return response.data['text'] as String?;
    } catch (e) {
      debugPrint('Cloud transcription failed: $e');
      return null;
    }
  }

  void dispose() {
    _speech.stop();
    _isListening = false;
  }
}

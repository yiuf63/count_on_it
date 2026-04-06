import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../api/voice_input_service.dart';

class ChatInputBar extends StatefulWidget {
  final Function(String text) onTextSubmitted;
  final Function(XFile image) onImageSelected;
  final Function(dynamic file)? onInvoiceSelected;
  final Function(String text)? onVoiceResult;
  final bool isOffline;
  final VoiceInputService? voiceService;

  const ChatInputBar({
    super.key,
    required this.onTextSubmitted,
    required this.onImageSelected,
    this.onInvoiceSelected,
    this.onVoiceResult,
    this.isOffline = false,
    this.voiceService,
  });

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final _controller = TextEditingController();
  final _picker = ImagePicker();
  final VoiceInputService _voiceService = VoiceInputService();
  bool _isListening = false;

  @override
  void dispose() {
    _controller.dispose();
    _voiceService.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onTextSubmitted(text);
    _controller.clear();
  }

  Future<void> _pickImage() async {
    final image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      widget.onImageSelected(image);
    }
  }

  Future<void> _pickInvoice() async {
    final file = await _picker.pickMedia();
    if (file != null && widget.onInvoiceSelected != null) {
      widget.onInvoiceSelected!(file);
    }
  }

  Future<void> _startVoice() async {
    if (_isListening) {
      _stopVoice();
      return;
    }

    setState(() => _isListening = true);

    await _voiceService.startListening(
      onResult: (text) {
        setState(() => _isListening = false);
        if (text.isNotEmpty) {
          if (widget.onVoiceResult != null) {
            widget.onVoiceResult!(text);
          } else {
            widget.onTextSubmitted(text);
          }
        }
      },
    );
  }

  void _stopVoice() {
    _voiceService.stopListening();
    setState(() => _isListening = false);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Column(
          children: [
            if (widget.isOffline)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: Text(
                  '当前离线，使用本地规则推断（联网后可升级为智能分析）',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            Row(
              children: [
                IconButton(
                  icon: Icon(_isListening ? Icons.mic : Icons.mic_none),
                  onPressed: _startVoice,
                  tooltip: _isListening ? '停止录音' : '语音输入',
                  color: _isListening ? Colors.red : null,
                ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: InputDecoration(
                      hintText: '说点什么，例如"海底捞吃了300"',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                    ),
                    maxLines: 3,
                    minLines: 1,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(Icons.photo),
                  onPressed: _pickImage,
                  tooltip: '选择图片',
                ),
                IconButton(
                  icon: const Icon(Icons.receipt_long),
                  onPressed: _pickInvoice,
                  tooltip: '上传发票',
                ),
                IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: _send,
                  tooltip: '发送',
                  color: Theme.of(context).colorScheme.primary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

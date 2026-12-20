import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'api_service.dart';

class VoiceReportScreen extends StatefulWidget {
  const VoiceReportScreen({super.key});
  @override
  State<VoiceReportScreen> createState() => _VoiceReportScreenState();
}

class _VoiceReportScreenState extends State<VoiceReportScreen> {
  final AudioRecorder _recorder = AudioRecorder();
  final TextEditingController _transcript = TextEditingController();
  String _language = 'od';
  String? _audioPath;
  String? _submissionId;
  bool _recording = false;
  bool _busy = false;
  bool _consent = false;
  bool _confirmed = false;
  String _status = 'Record a clear description of the civic issue.';
  Timer? _clock;
  int _seconds = 0;

  @override
  void dispose() {
    _clock?.cancel();
    _recorder.dispose();
    _transcript.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      if (!await _recorder.hasPermission()) {
        setState(
          () => _status = 'Microphone permission is required to record.',
        );
        return;
      }
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/fixmyindia_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );
      setState(() {
        _audioPath = null;
        _seconds = 0;
        _recording = true;
        _status = 'Recording. Describe the issue and its location.';
      });
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _seconds++);
      });
    } catch (e) {
      setState(() => _status = 'Could not start recording: $e');
    }
  }

  Future<void> _stop() async {
    try {
      final path = await _recorder.stop();
      _clock?.cancel();
      setState(() {
        _recording = false;
        _audioPath = path;
        _status = path == null
            ? 'Recording was not saved.'
            : 'Recording ready. Review consent before transcription.';
      });
    } catch (e) {
      setState(() {
        _recording = false;
        _status = 'Could not stop recording: $e';
      });
    }
  }

  Future<void> _transcribe() async {
    final path = _audioPath;
    if (path == null || !_consent) return;
    setState(() {
      _busy = true;
      _status = 'Uploading privately and requesting transcription…';
    });
    try {
      final uploadId = await api.uploadPrivateAudio(File(path));
      final result = await api.post('/voice/transcriptions', {
        'uploadId': uploadId,
        'language': _language,
        'consent': true,
      });
      if (result is! Map || result['id'] is! String) {
        throw const ApiException('Unexpected transcription response.');
      }
      setState(() {
        _submissionId = result['id'] as String;
        _transcript.text = (result['transcript'] ?? '').toString();
        _status = 'Transcript ready. Correct it before confirming.';
      });
    } catch (e) {
      setState(() => _status = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    final id = _submissionId;
    if (id == null || _transcript.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _status = 'Confirming your edited transcript…';
    });
    try {
      final result = await api.post('/voice/transcriptions/$id/confirm', {
        'transcript': _transcript.text.trim(),
      });
      if (!mounted) return;
      setState(() {
        _confirmed = result is Map && result['status'] == 'confirmed';
        _status = _confirmed
            ? 'Transcript confirmed. Continue to the report form to attach it to your issue.'
            : 'Confirmation response received.';
      });
    } catch (e) {
      setState(() => _status = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Voice report')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFFE5F3EB),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.mic_none, size: 34, color: Color(0xFF16845B)),
              const SizedBox(height: 12),
              const Text(
                'Speak. Review. Report.',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF172B4D),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Describe what happened, where it happened, and what needs fixing. Your audio stays private.',
                style: TextStyle(height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const Text(
          'Recording language',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _language,
          items: const [
            DropdownMenuItem(value: 'od', child: Text('Odia')),
            DropdownMenuItem(value: 'hi', child: Text('Hindi')),
            DropdownMenuItem(value: 'en', child: Text('English')),
          ],
          onChanged: _busy || _submissionId != null
              ? null
              : (v) {
                  if (v != null) setState(() => _language = v);
                },
        ),
        const SizedBox(height: 20),
        Center(
          child: Text(
            '${(_seconds ~/ 60).toString().padLeft(2, '0')}:${(_seconds % 60).toString().padLeft(2, '0')}',
            style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy ? null : (_recording ? _stop : _start),
          icon: Icon(_recording ? Icons.stop : Icons.mic),
          label: Text(_recording ? 'Stop recording' : 'Start recording'),
        ),
        const SizedBox(height: 10),
        Text(
          _status,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF667085)),
        ),
        if (_audioPath != null && _submissionId == null) ...[
          const SizedBox(height: 18),
          CheckboxListTile(
            value: _consent,
            onChanged: _busy
                ? null
                : (v) => setState(() => _consent = v ?? false),
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'I consent to sending this private audio to the configured transcription service.',
            ),
            controlAffinity: ListTileControlAffinity.leading,
          ),
          FilledButton(
            onPressed: _busy || !_consent ? null : _transcribe,
            child: const Text('Transcribe recording'),
          ),
        ],
        if (_submissionId != null) ...[
          const SizedBox(height: 22),
          const Text(
            'Review transcript',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _transcript,
            minLines: 5,
            maxLines: 10,
            enabled: !_busy && !_confirmed,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: 'Your transcript will appear here…',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy || _confirmed ? null : _confirm,
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Confirm edited transcript'),
          ),
          if (_confirmed)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: FilledButton.icon(
                onPressed: () => Navigator.of(context).pop({
                  'transcript': _transcript.text.trim(),
                  'voiceSubmissionId': _submissionId,
                }),
                icon: const Icon(Icons.post_add),
                label: const Text('Use in report form'),
              ),
            ),
        ],
      ],
    ),
  );
}

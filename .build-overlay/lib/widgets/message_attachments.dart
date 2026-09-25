import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../core/theme/nexora_theme.dart';
import '../models/message.dart';
import '../services/chat_service.dart';

class ImageMessageAttachment extends StatefulWidget {
  const ImageMessageAttachment({
    super.key,
    required this.message,
    required this.service,
  });

  final ChatMessage message;
  final ChatService service;

  @override
  State<ImageMessageAttachment> createState() =>
      _ImageMessageAttachmentState();
}

class _ImageMessageAttachmentState extends State<ImageMessageAttachment> {
  late final Future<String> _url = widget.service.createAttachmentUrl(
    widget.message.attachmentPath!,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: _url,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const SizedBox(
              width: 220,
              height: 160,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final url = snapshot.requireData;
          return InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => _FullScreenImage(url: url)),
            ),
            child: Hero(
              tag: 'image:${widget.message.id}',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  url,
                  width: 240,
                  height: 220,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    width: 220,
                    height: 140,
                    child: Center(child: Icon(Icons.broken_image_outlined)),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _FullScreenImage extends StatelessWidget {
  const _FullScreenImage({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black),
        body: Center(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 5,
            child: Image.network(url, fit: BoxFit.contain),
          ),
        ),
      );
}

class AudioMessageAttachment extends StatefulWidget {
  const AudioMessageAttachment({
    super.key,
    required this.message,
    required this.service,
  });

  final ChatMessage message;
  final ChatService service;

  @override
  State<AudioMessageAttachment> createState() =>
      _AudioMessageAttachmentState();
}

class _AudioMessageAttachmentState extends State<AudioMessageAttachment> {
  final AudioPlayer _player = AudioPlayer();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _loading = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _subscriptions.add(_player.positionStream.listen((value) {
      if (mounted) setState(() => _position = value);
    }));
    _subscriptions.add(_player.durationStream.listen((value) {
      if (mounted) setState(() => _duration = value ?? Duration.zero);
    }));
    _subscriptions.add(_player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _playing = state.playing &&
            state.processingState != ProcessingState.completed;
        if (state.processingState == ProcessingState.completed) {
          _position = Duration.zero;
        }
      });
    }));
  }

  Future<void> _toggle() async {
    if (_loading) return;
    try {
      if (!_loaded) {
        setState(() => _loading = true);
        final url = await widget.service.createAttachmentUrl(
          widget.message.attachmentPath!,
        );
        await _player.setUrl(url);
        _loaded = true;
      }
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      if (_player.playing) {
        await _player.pause();
      } else {
        unawaited(_player.play());
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _time(Duration value) {
    final minutes = value.inMinutes;
    final seconds = value.inSeconds.remainder(60);
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maximum = _duration.inMilliseconds <= 0
        ? 1.0
        : _duration.inMilliseconds.toDouble();
    final current = _position.inMilliseconds
        .clamp(0, maximum.toInt())
        .toDouble();
    return SizedBox(
      width: 250,
      child: Row(children: [
        IconButton.filled(
          onPressed: _toggle,
          style: IconButton.styleFrom(
            backgroundColor: NexoraColors.primary,
            foregroundColor: Colors.black,
          ),
          icon: _loading
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Slider(
              value: current,
              max: maximum,
              onChanged: _loaded
                  ? (value) => _player.seek(
                        Duration(milliseconds: value.round()),
                      )
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                '${_time(_position)} / ${_time(_duration)}',
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

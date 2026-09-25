import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../core/theme/nexora_theme.dart';
import '../../models/call.dart';
import '../../services/call_service.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({super.key, required this.call, required this.title});

  final NexoraCall call;
  final String title;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final _service = CallService();
  Room? _room;
  bool _connecting = true;
  bool _microphone = true;
  bool _camera = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _camera = widget.call.isVideo;
    _connect();
  }

  Future<void> _connect() async {
    try {
      final credentials = await _service.createRoomToken(widget.call.id);
      final room = Room(roomOptions: const RoomOptions(
        adaptiveStream: true,
        dynacast: true,
      ));
      room.addListener(_roomChanged);
      await room.connect(credentials.url, credentials.token);
      await room.localParticipant?.setMicrophoneEnabled(true);
      if (_camera) {
        await room.localParticipant?.setCameraEnabled(true);
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _room = room;
        _connecting = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = 'Não foi possível conectar a chamada.';
        });
      }
    }
  }

  void _roomChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  VideoTrack? _videoTrack({required bool local}) {
    final room = _room;
    if (room == null) {
      return null;
    }
    if (local) {
      final participant = room.localParticipant;
      if (participant == null) {
        return null;
      }
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (track is VideoTrack) {
          return track;
        }
      }
    } else if (room.remoteParticipants.values.isNotEmpty) {
      for (final publication
          in room.remoteParticipants.values.first.videoTrackPublications) {
        final track = publication.track;
        if (track is VideoTrack) {
          return track;
        }
      }
    }
    return null;
  }

  Future<void> _toggleMicrophone() async {
    final value = !_microphone;
    await _room?.localParticipant?.setMicrophoneEnabled(value);
    if (mounted) {
      setState(() => _microphone = value);
    }
  }

  Future<void> _toggleCamera() async {
    final value = !_camera;
    await _room?.localParticipant?.setCameraEnabled(value);
    if (mounted) {
      setState(() => _camera = value);
    }
  }

  Future<void> _hangUp() async {
    await _service.end(widget.call.id);
    if (mounted) {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    final room = _room;
    if (room != null) {
      room.removeListener(_roomChanged);
      room.disconnect();
      room.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remote = _videoTrack(local: false);
    final local = _videoTrack(local: true);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _hangUp();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(children: [
            Positioned.fill(
              child: remote != null
                  ? VideoTrackRenderer(remote, fit: VideoViewFit.cover)
                  : Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const CircleAvatar(radius: 48, backgroundColor: NexoraColors.surfaceHigh, child: Icon(Icons.person, size: 50)),
                      const SizedBox(height: 18),
                      Text(widget.title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(_error ?? (_connecting ? 'Conectando…' : 'Aguardando a outra pessoa…'), style: const TextStyle(color: NexoraColors.mutedText)),
                      if (_connecting) const Padding(padding: EdgeInsets.only(top: 18), child: CircularProgressIndicator()),
                    ])),
            ),
            if (local != null)
              Positioned(top: 18, right: 14, width: 110, height: 160,
                child: ClipRRect(borderRadius: BorderRadius.circular(16), child: VideoTrackRenderer(local, fit: VideoViewFit.cover))),
            Positioned(left: 20, right: 20, bottom: 28, child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _CallButton(icon: _microphone ? Icons.mic : Icons.mic_off, onPressed: _toggleMicrophone),
              _CallButton(icon: _camera ? Icons.videocam : Icons.videocam_off, onPressed: _toggleCamera),
              _CallButton(icon: Icons.call_end, color: NexoraColors.danger, onPressed: _hangUp),
            ])),
          ]),
        ),
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({required this.icon, required this.onPressed, this.color});
  final IconData icon;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => IconButton.filled(
        onPressed: onPressed,
        style: IconButton.styleFrom(backgroundColor: color ?? const Color(0xCC303030), fixedSize: const Size(58, 58)),
        icon: Icon(icon, size: 28),
      );
}

import 'dart:async';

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
  StreamSubscription<NexoraCall?>? _callSubscription;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _camera = widget.call.isVideo;
    _callSubscription = _service.watchCall(widget.call.id).listen((call) {
      if (!mounted || _closing || call == null) return;
      if (call.status == 'ended' ||
          call.status == 'declined' ||
          call.status == 'missed') {
        _closing = true;
        unawaited(_disconnectRoom());
        Navigator.of(context).pop();
      }
    });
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

  List<VideoTrack> _remoteVideoTracks() {
    final room = _room;
    if (room == null) return const <VideoTrack>[];
    final tracks = <VideoTrack>[];
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        final track = publication.track;
        if (track is VideoTrack) tracks.add(track);
      }
    }
    return tracks;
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
    if (_closing) return;
    _closing = true;
    await _service.end(widget.call);
    await _disconnectRoom();
    if (mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _disconnectRoom() async {
    final room = _room;
    _room = null;
    if (room == null) return;
    room.removeListener(_roomChanged);
    await room.disconnect();
    await room.dispose();
  }

  @override
  void dispose() {
    _callSubscription?.cancel();
    unawaited(_disconnectRoom());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remotes = _remoteVideoTracks();
    final remote = remotes.isEmpty ? null : remotes.first;
    final local = _videoTrack(local: true);
    final status = _error ??
        (_connecting ? 'Conectando…' : 'Chamada protegida pela Nexora');
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _hangUp();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: remotes.isNotEmpty
                    ? widget.call.isGroup
                        ? GridView.builder(
                            padding: EdgeInsets.zero,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: remotes.length <= 1 ? 1 : 2,
                              childAspectRatio: 9 / 16,
                            ),
                            itemCount: remotes.length,
                            itemBuilder: (_, index) => VideoTrackRenderer(
                              remotes[index],
                              fit: VideoViewFit.cover,
                            ),
                          )
                        : VideoTrackRenderer(remote!, fit: VideoViewFit.cover)
                    : const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment.topCenter,
                            radius: 1.15,
                            colors: [
                              Color(0x552EEA82),
                              Color(0xFF101914),
                              Colors.black,
                            ],
                            stops: [0, .48, 1],
                          ),
                        ),
                      ),
              ),
              if (remotes.isEmpty)
                Positioned.fill(
                  child: Column(
                    children: [
                      const Spacer(flex: 2),
                      Container(
                        width: 116,
                        height: 116,
                        decoration: BoxDecoration(
                          color: NexoraColors.surfaceHigh,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0x552EEA82),
                            width: 3,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x552EEA82),
                              blurRadius: 36,
                              spreadRadius: 3,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.person_rounded,
                          size: 62,
                          color: NexoraColors.primary,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        widget.title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -.7,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x99101613),
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(color: NexoraColors.outline),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_connecting) ...[
                              const SizedBox.square(
                                dimension: 13,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ] else
                              const Padding(
                                padding: EdgeInsets.only(right: 7),
                                child: Icon(
                                  Icons.lock_rounded,
                                  size: 14,
                                  color: NexoraColors.primary,
                                ),
                              ),
                            Text(
                              widget.call.isGroup && !_connecting && _error == null
                                  ? '${_room?.remoteParticipants.length ?? 0} participante(s) conectado(s)'
                                  : status,
                              style: const TextStyle(
                                color: NexoraColors.mutedText,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(flex: 3),
                    ],
                  ),
                ),
              if (local != null)
                Positioned(
                  top: 18,
                  right: 14,
                  width: 112,
                  height: 166,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: const Color(0x662EEA82),
                        width: 2,
                      ),
                      boxShadow: const [
                        BoxShadow(color: Colors.black54, blurRadius: 18),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child:
                        VideoTrackRenderer(local, fit: VideoViewFit.cover),
                  ),
                ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 18,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                  decoration: BoxDecoration(
                    color: const Color(0xE6141916),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: NexoraColors.outline),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _CallButton(
                        icon: _microphone ? Icons.mic_rounded : Icons.mic_off,
                        label: _microphone ? 'Microfone' : 'Silenciado',
                        active: _microphone,
                        onPressed: _toggleMicrophone,
                      ),
                      _CallButton(
                        icon: _camera
                            ? Icons.videocam_rounded
                            : Icons.videocam_off_rounded,
                        label: _camera ? 'Câmera' : 'Sem câmera',
                        active: _camera,
                        onPressed: _toggleCamera,
                      ),
                      _CallButton(
                        icon: Icons.call_end_rounded,
                        label: 'Encerrar',
                        color: NexoraColors.danger,
                        onPressed: _hangUp,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CallButton extends StatelessWidget {
  const _CallButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
    this.active = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;
  final bool active;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.filled(
            onPressed: onPressed,
            style: IconButton.styleFrom(
              backgroundColor: color ??
                  (active
                      ? const Color(0xFF2B3831)
                      : const Color(0xFF39423D)),
              foregroundColor: Colors.white,
              fixedSize: const Size(58, 58),
            ),
            icon: Icon(icon, size: 27),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              color: NexoraColors.mutedText,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );
}

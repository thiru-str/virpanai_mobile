import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';
import 'package:waioz/utility/app_colors.dart';

bool isValidMiniPosIntroUrl(dynamic value) {
  final uri = Uri.tryParse('${value ?? ''}'.trim());
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
}

bool shouldShowMiniPosInterest({
  required Map<String, dynamic> status,
  required String? customerId,
}) {
  if (customerId == null || customerId.isEmpty) return false;
  if (status['enabled'] != true) {
    return false;
  }
  if (!isValidMiniPosIntroUrl(status['introduction_video_url'])) return false;
  return status['interest_response'] != 'yes' &&
      status['interest_response'] != 'no';
}

/// This prompt stays open while the introduction plays. Only a saved answer
/// closes it, so an accidental back gesture cannot silently decline an offer.
class MiniPosInterestDialog extends StatefulWidget {
  const MiniPosInterestDialog({
    super.key,
    required this.onAnswer,
    this.onViewIntro,
  });

  final Future<void> Function(bool interested) onAnswer;
  final Future<void> Function()? onViewIntro;

  @override
  State<MiniPosInterestDialog> createState() => _MiniPosInterestDialogState();
}

class _MiniPosInterestDialogState extends State<MiniPosInterestDialog> {
  bool _saving = false;
  String? _error;

  Future<void> _answer(bool interested) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onAnswer(interested);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _viewIntro() async {
    try {
      await widget.onViewIntro?.call();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open the introduction video.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => MiniPosTheme(
          child: PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: AppColors.primary.withValues(alpha: 0.2)),
          ),
          title: const Text('Interested in EZY EMI?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'Sell to customers with EMI and card payment options.'),
              if (widget.onViewIntro != null) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  style:
                      TextButton.styleFrom(foregroundColor: AppColors.primary),
                  onPressed: _viewIntro,
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('View intro'),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
          actions: [
            TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.primary),
                onPressed: _saving ? null : () => _answer(false),
                child: const Text('No')),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white),
                onPressed: _saving ? null : () => _answer(true),
                child: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Yes')),
          ],
        ),
      ));
}

/// Plays either the introduction or the tutorial without leaving the app.
class MiniPosVideoPage extends StatefulWidget {
  const MiniPosVideoPage({
    super.key,
    required this.url,
    this.title = 'Introduction video',
    this.autoPlay = false,
  });

  final String url;
  final String title;
  final bool autoPlay;

  @override
  State<MiniPosVideoPage> createState() => _MiniPosVideoPageState();
}

class _MiniPosVideoPageState extends State<MiniPosVideoPage> {
  late final VideoPlayerController _controller;
  late final Future<void> _initialize;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _initialize = _controller.initialize().then((_) async {
      if (mounted && widget.autoPlay) await _controller.play();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MiniPosScaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: LayoutBuilder(
          builder: (context, constraints) => Center(
            child: FutureBuilder<void>(
              future: _initialize,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Could not load the video.'),
                  );
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const CircularProgressIndicator();
                }
                final ratio = _controller.value.aspectRatio;
                final height = math.max(1.0, constraints.maxHeight - 80);
                final width = math.min(constraints.maxWidth, height * ratio);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: width,
                      height: width / ratio,
                      child: VideoPlayer(_controller),
                    ),
                    SizedBox(
                      width: width,
                      child: VideoProgressIndicator(_controller,
                          allowScrubbing: true),
                    ),
                    const SizedBox(height: 16),
                    IconButton.filled(
                      tooltip: _controller.value.isPlaying ? 'Pause' : 'Play',
                      onPressed: () async {
                        if (_controller.value.isPlaying) {
                          await _controller.pause();
                        } else {
                          await _controller.play();
                        }
                        if (mounted) setState(() {});
                      },
                      icon: Icon(_controller.value.isPlaying
                          ? Icons.pause
                          : Icons.play_arrow),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
}

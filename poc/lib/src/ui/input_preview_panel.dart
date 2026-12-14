import 'package:flutter/material.dart';

import '../camera/camera_session.dart';

/// Shows the buffer that was actually handed to ML Kit.
///
/// If this looks like the room, the pixel data is sound and any detection
/// failure is downstream. If it is noise, stripes, a flat colour or visibly
/// skewed, the format or stride handling is wrong. Nothing else in the app
/// distinguishes those two cases.
class InputPreviewPanel extends StatelessWidget {
  const InputPreviewPanel({super.key, required this.session});

  final CameraSession session;

  @override
  Widget build(BuildContext context) {
    final image = session.inputThumbnail;

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                session.lumaOnlyPreview ? 'ML input (luma)' : 'ML input',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9.5,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: session.toggleLumaOnlyPreview,
                child: const Icon(
                  Icons.invert_colors,
                  size: 14,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: 120,
            height: 120,
            child: image == null
                ? const Center(
                    child: Text(
                      'waiting…',
                      style: TextStyle(
                        color: Colors.white38,
                        fontSize: 9.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  )
                : FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: image.width.toDouble(),
                      height: image.height.toDouble(),
                      child: RawImage(
                        image: image,
                        filterQuality: FilterQuality.none,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 2),
          const Text(
            'unrotated, as ML Kit sees it',
            style: TextStyle(
              color: Colors.white38,
              fontSize: 8,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }
}

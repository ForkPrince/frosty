import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/channel/video/linux_video_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Video surface for Linux desktop, rendering the libmpv output of
/// [LinuxVideoStore] through `media_kit_video`.
class LinuxVideo extends StatelessWidget {
  final LinuxVideoStore videoStore;

  const LinuxVideo({super.key, required this.videoStore});

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) {
        final error = videoStore.error;
        final isOffline =
            !videoStore.loading &&
            videoStore.streamInfo == null &&
            error == null;

        return ColoredBox(
          color: Colors.black,
          child: Stack(
            children: [
              if (!isOffline)
                Video(
                  controller: videoStore.videoController,
                  controls: NoVideoControls,
                ),
              if (error != null)
                Align(
                  alignment: const Alignment(0, 0.3),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      error,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              if (isOffline)
                const Center(
                  child: Icon(
                    Icons.tv_off_rounded,
                    color: Colors.white24,
                    size: 32,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

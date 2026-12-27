// import removed: flutter_colorpicker
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:frosty/screens/settings/stores/settings_store.dart';
import 'package:frosty/screens/settings/widgets/settings_list_switch.dart';
import 'package:frosty/services/window_controller.dart';
import 'package:frosty/utils/platform.dart';
import 'package:frosty/widgets/accent_color_setting.dart';
import 'package:frosty/widgets/external_browser_setting.dart';
// import removed: frosty/widgets/dialog.dart
import 'package:frosty/widgets/section_header.dart';
import 'package:frosty/widgets/settings_page_layout.dart';
import 'package:frosty/widgets/theme_selection_setting.dart';
import 'package:material_ui/material_ui.dart';

class GeneralSettings extends StatelessWidget {
  final SettingsStore settingsStore;

  const GeneralSettings({super.key, required this.settingsStore});

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (context) => SettingsPageLayout(
        children: [
          const SectionHeader('Theme', isFirst: true),
          ThemeSelectionSetting(settingsStore: settingsStore),
          AccentColorSetting(settingsStore: settingsStore),
          const SectionHeader('Stream card'),
          SettingsListSwitch(
            title: 'Large stream cards',
            value: settingsStore.largeStreamCard,
            onChanged: (newValue) => settingsStore.largeStreamCard = newValue,
          ),
          SettingsListSwitch(
            title: 'Show thumbnails',
            value: settingsStore.showThumbnails,
            onChanged: (newValue) => settingsStore.showThumbnails = newValue,
          ),
          const SectionHeader('Links'),
          ExternalBrowserSetting(settingsStore: settingsStore),
          const SectionHeader('Interface'),
          SettingsListSwitch(
            title: 'Force TV interface',
            subtitle: const Text(
              'Uses the TV layout with D-pad/keyboard navigation on any device. Restart Frosty to apply.',
            ),
            value: settingsStore.forceTvUi,
            onChanged: (newValue) => settingsStore.forceTvUi = newValue,
          ),
          if (isLinuxDesktop)
            SettingsListSwitch(
              title: 'Fullscreen window',
              subtitle: const Text('Hides the title bar and fills the screen.'),
              value: settingsStore.desktopFullscreen,
              onChanged: (newValue) {
                settingsStore.desktopFullscreen = newValue;
                WindowController.setFullscreen(newValue);
              },
            ),
        ],
      ),
    );
  }
}

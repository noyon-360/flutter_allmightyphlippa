import 'package:flutx_core/core/debug_print.dart';
import 'package:get/get.dart';

import 'hive_storage_service.dart';

/// Grid or list for the Movies / Series pages (client, Android TV V1: "add
/// a grid view and let users switch layouts"). Remembered on the device.
class BrowseLayoutService {
  BrowseLayoutService._();
  static final BrowseLayoutService to = BrowseLayoutService._();

  static const _key = 'browse_layout_grid';

  /// TV defaults to the poster grid; phones keep their list.
  late final RxBool grid = RxBool(_load());

  bool _load() {
    if (!HiveStorageService.isInitialized) return true;
    try {
      return HiveStorageService().get<bool?>(_key) ?? true;
    } catch (e) {
      DPrint.error('BrowseLayout: could not read setting: $e');
      return true;
    }
  }

  Future<void> setGrid(bool value) async {
    grid.value = value;
    if (!HiveStorageService.isInitialized) return;
    try {
      await HiveStorageService().put(_key, value);
    } catch (e) {
      DPrint.error('BrowseLayout: could not save setting: $e');
    }
  }
}

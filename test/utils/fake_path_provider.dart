import 'package:clock_app/common/data/paths.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class FakePathProvider extends PathProviderPlatform {
  FakePathProvider(this.directory);

  final String directory;

  @override
  Future<String?> getApplicationDocumentsPath() async => directory;
}

/// Points the app storage of the current isolate to [directory].
Future<void> initializeFakeAppDataDirectory(String directory) async {
  PathProviderPlatform.instance = FakePathProvider(directory);
  await initializeAppDataDirectory();
}

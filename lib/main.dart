import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app/bili_app.dart';
import 'app/dependencies.dart';
import 'core/logging/core_diagnostic_log.dart';
import 'core/presentation/bili_widgets_binding.dart';
import 'core/presentation/window_input_focus.dart';

/// iPad Air 4 / iPadOS 15.7.2 application entrypoint.
///
/// The upstream desktop window bootstrap is intentionally absent: iOS has one
/// implicit Flutter view, and compiling macOS/Windows windowing code into this
/// build only adds SDK compatibility risk and dead native channels.
Future<void> main() async {
  BiliWidgetsBinding.ensureInitialized();
  WindowInputFocus.instance.initialize();

  final coreLog = await CoreDiagnosticLog.create();
  coreLog?.record(CoreDiagnosticEvent.startup);

  final previousFrameworkError = FlutterError.onError;
  FlutterError.onError = (details) {
    coreLog?.record(
      CoreDiagnosticEvent.frameworkError,
      error: details.exception,
      stack: details.stack,
    );
    previousFrameworkError?.call(details);
  };
  final previousAsyncError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    coreLog?.record(
      CoreDiagnosticEvent.unhandledError,
      error: error,
      stack: stack,
    );
    return previousAsyncError?.call(error, stack) ?? false;
  };

  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString(
      'assets/fonts/harmonyos_sans/LICENSE.txt',
    );
    // The supplied license has trailing NUL padding; retain the source intact.
    yield LicenseEntryWithLineBreaks([
      'HarmonyOS Sans',
    ], license.replaceAll('\u0000', ''));
    yield LicenseEntryWithLineBreaks([
      'Simple Icons (Bilibili)',
    ], await rootBundle.loadString('assets/branding/bilibili_LICENSE.md'));
    yield LicenseEntryWithLineBreaks(
      ['scroll_animator (Chromium)'],
      await rootBundle.loadString(
        'assets/licenses/scroll_animator_chromium.txt',
      ),
    );
  });

  try {
    final dependencies = await AppDependencies.create(coreLog: coreLog);
    runApp(dependencies.scope(BiliApp(dependencies: dependencies)));
    coreLog?.record(CoreDiagnosticEvent.ready);
  } catch (error, stack) {
    coreLog?.record(
      CoreDiagnosticEvent.bootstrapFailure,
      error: error,
      stack: stack,
    );
    await coreLog?.flush();
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'BiliSail 启动失败。请确认应用目录完整、本地数据目录可写，随后重新启动。',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

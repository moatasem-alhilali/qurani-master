import 'dart:io' as io show Directory;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:quran_library/quran.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.docsPath);

  final String docsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => docsPath;
}

/// The saved place lives in memory and there is no Quran data: only the pager
/// is under test.
class _Repository extends QuranRepository {
  _Repository(this.saved);

  int? saved;

  @override
  int? getLastPage() => saved;

  @override
  void saveLastPage(int lastPage) => saved = lastPage;

  @override
  Future<List<dynamic>> getQuranDataV3() async =>
      throw UnsupportedError('no Quran data in this test');

  @override
  Future<Map<String, dynamic>> getSurahs() async =>
      throw UnsupportedError('no Quran data in this test');
}

/// The pager as QuranLibraryScreen builds it, without the rest of the screen.
class _Reader extends StatelessWidget {
  const _Reader({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = QuranCtrl.instance;
    return PatchedPreloadPageView.builder(
      controller: ctrl.getPageController(context),
      itemCount: 604,
      padEnds: false,
      onPageChanged: (index) => ctrl.saveLastPage(index + 1),
      itemBuilder: (_, index) => Center(child: Text('page ${index + 1}')),
    );
  }
}

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

int _pageOf(ScrollPosition position) =>
    (position.pixels / position.viewportDimension).round();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final docs = await io.Directory.systemTemp.createTemp('quran_reader_');
    PathProviderPlatform.instance = _FakePathProvider(docs.path);
    await GetStorage.init();
  });

  setUp(() async {
    // The reader stopped on page 50 in an earlier session.
    Get.put(QuranCtrl(quranRepository: _Repository(50)));
    await QuranCtrl.instance.ensureCoreDataLoaded();
  });

  tearDown(Get.reset);

  testWidgets('reopening the mushaf lands where the reader stopped',
      (tester) async {
    final ctrl = QuranCtrl.instance;

    ctrl.openReaderAt(ctrl.lastPage - 1);
    await tester.pumpWidget(_app(const _Reader()));
    expect(ctrl.quranPagesController.safePage, 49);

    ctrl.quranPagesController.safeJumpToPage(59);
    await tester.pump();
    expect(ctrl.lastPage, 60);

    // Back to the home screen: the reader goes, the shared controller stays.
    await tester.pumpWidget(_app(const SizedBox()));
    expect(ctrl.quranPagesController.hasClients, isFalse);

    ctrl.openReaderAt(ctrl.lastPage - 1);
    await tester.pumpWidget(_app(const _Reader()));
    expect(ctrl.quranPagesController.safePage, 59);
    expect(ctrl.state.currentPageNumber.value, 60);
  });

  testWidgets('a reader opened over another starts on its own page',
      (tester) async {
    final ctrl = QuranCtrl.instance;
    Widget readers({required bool top}) => _app(
          Stack(
            children: [
              const Positioned.fill(child: _Reader(key: ValueKey('below'))),
              if (top)
                const Positioned.fill(child: _Reader(key: ValueKey('top'))),
            ],
          ),
        );

    ctrl.openReaderAt(99);
    await tester.pumpWidget(readers(top: false));

    ctrl.openReaderAt(299);
    await tester.pumpWidget(readers(top: true));
    await tester.pump();

    final positions = ctrl.quranPagesController.positions.toList();
    expect(positions, hasLength(2));
    expect(_pageOf(positions.first), 99, reason: 'the reader below stays');
    expect(_pageOf(positions.last), 299);
    expect(ctrl.state.currentPageNumber.value, 300);
  });

  testWidgets('on a wide screen the reader opens on the page asked for',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ctrl = QuranCtrl.instance;

    // Not the saved page 50: an ayah on page 300 was asked for.
    ctrl.openReaderAt(299);
    await tester.pumpWidget(_app(const _Reader()));

    final controller = ctrl.quranPagesController;
    expect(controller.viewportFraction, 0.5);
    // Two pages side by side, so the pair 299–300 starts at index 298.
    expect(controller.safePage, 298);
  });
}

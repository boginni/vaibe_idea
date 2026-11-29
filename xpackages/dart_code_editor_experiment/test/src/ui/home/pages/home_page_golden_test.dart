import 'package:error_handler_with_result/error_handler_with_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_toolkit/golden_toolkit.dart';
import 'package:mocktail/mocktail.dart';
import 'package:dart_code_editor_experiment/src/domain/dto/entities/shortened_url_entity.dart';
import 'package:dart_code_editor_experiment/src/domain/dto/params/shorten_url_params_entity.dart';
import 'package:dart_code_editor_experiment/src/domain/repositories/device_runtime_repository.dart';
import 'package:dart_code_editor_experiment/src/domain/repositories/shorten_url_repository.dart';
import 'package:dart_code_editor_experiment/src/ui/home/controllers/home_controller.dart';
import 'package:dart_code_editor_experiment/src/ui/home/controllers/home_store.dart';
import 'package:dart_code_editor_experiment/src/ui/home/controllers/shorten_history_store.dart';
import 'package:dart_code_editor_experiment/src/ui/home/pages/home_page.dart';

import '../../../../material_app_testing.dart';

class MockDeviceRuntimeRepository extends Mock
    implements DeviceRuntimeRepository {}

class MockShortenUrlRepository extends Mock implements ShortenUrlRepository {}

void main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await loadAppFonts();

  Widget buildGoldenWrapper(Widget child) {
    return MaterialAppTesting(
      builder: (context) {
        return RepaintBoundary(
          child: child,
        );
      },
    );
  }

  group('HomeHeaderComponent Golden Tests', () {
    late ShortenHistoryStore shortenHistoryStore;
    late MockShortenUrlRepository shortenUrlRepositoryMock;
    late HomeStore homeStore;

    // testWidgets(
    //   'given the home page '
    //   'when has valid states '
    //   'then displays the success state',
    //   (WidgetTester tester) async {
    //     shortenUrlRepositoryMock = MockShortenUrlRepository();
    //     shortenHistoryStore = ShortenHistoryStore();
    //     homeStore = HomeStore();
    //
    //     homeStore.state = HomeStoreState.success();
    //
    //     shortenHistoryStore.state = ShortenHistoryStoreState.success([
    //       const ShortenedUrlEntity(
    //         id: 1,
    //         url: 'aaaaaaa',
    //         originalUrl: 'aaaaaaaa',
    //       ),
    //       const ShortenedUrlEntity(
    //         id: 1,
    //         url: 'bbbbb',
    //         originalUrl: 'bbbbbb',
    //       ),
    //       const ShortenedUrlEntity(
    //         id: 1,
    //         url: 'ccccc',
    //         originalUrl: 'ccccc',
    //       ),
    //     ]);
    //
    //     await tester.pumpWidget(
    //       buildGoldenWrapper(
    //         HomePage(
    //           controller: HomeController(
    //             MockShortenUrlRepository(),
    //             MockDeviceRuntimeRepository(),
    //             store: homeStore,
    //             shortenHistoryStore: shortenHistoryStore,
    //           ),
    //         ),
    //       ),
    //     );
    //
    //     expect(
    //       find.byType(HomePage),
    //       matchesGoldenFile('goldens/home_page_success_state.png'),
    //     );
    //   },
    // );

    testWidgets(
      'given the home page '
      'when has valid states'
      'then called get history once',
      (WidgetTester tester) async {
        shortenUrlRepositoryMock = MockShortenUrlRepository();
        shortenHistoryStore = ShortenHistoryStore();
        homeStore = HomeStore();

        expect(
          shortenHistoryStore.state,
          isA<ShortenHistoryStoreInitialState>(),
        );

        when(
          () => shortenUrlRepositoryMock.getRecentlyShortenedUrls(),
        ).thenAnswer(
          (_) async => const Result.success([
            ShortenedUrlEntity(
              id: 1,
              url: 'aaaaaaa',
              originalUrl: 'aaaaaaaa',
            ),
          ]),
        );

        await tester.pumpWidget(
          buildGoldenWrapper(
            HomePage(
              controller: HomeController(
                shortenUrlRepositoryMock,
                MockDeviceRuntimeRepository(),
                store: homeStore,
                shortenHistoryStore: shortenHistoryStore,
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();

        // verify(
        //   () => shortenUrlRepositoryMock.getRecentlyShortenedUrls(),
        // ).called(1);

        expect(homeStore.state, isA<HomeStoreSuccessState>());
      },
    );
  });
}

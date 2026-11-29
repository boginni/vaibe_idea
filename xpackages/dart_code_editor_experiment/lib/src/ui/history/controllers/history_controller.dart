import 'dart:async';

import '../../../domain/repositories/device_runtime_repository.dart';
import '../../../domain/repositories/shorten_url_repository.dart';
import '../../home/controllers/shorten_history_store.dart';

class HistoryController {
  final ShortenHistoryStore shortenHistoryStore;
  final ShortenUrlRepository repository;
  final DeviceRuntimeRepository runtimeRepository;

  const HistoryController(
    this.repository,
    this.runtimeRepository, {
    required this.shortenHistoryStore,
  });

  Future<void> init() async {
    if (shortenHistoryStore.state is ShortenHistoryStoreInitialState) {
      await Future.delayed(const .new(milliseconds: 250));
      await loadHistory();
    }
  }

  Future<void> loadHistory() async {
    final result = await repository.getRecentlyShortenedUrls();

    if (result.isFailure) {
      shortenHistoryStore.state = ShortenHistoryStoreState.failure(
        result.failure,
      );

      result.failure.throwError();
    }

    final entities = result.success;

    if (entities.isEmpty) {
      shortenHistoryStore.state = ShortenHistoryStoreState.empty();

      return;
    }

    shortenHistoryStore.state = ShortenHistoryStoreState.success(
      result.success,
    );

    return;
  }
}

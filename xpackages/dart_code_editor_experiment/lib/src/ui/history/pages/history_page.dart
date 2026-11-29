import 'package:error_handler_with_result/error_handler_with_result.dart';
import 'package:flutter/material.dart';
import 'package:app_l10n/app_l10n.dart';

import '../../../domain/dto/entities/shortened_url_entity.dart';
import '../../home/controllers/shorten_history_store.dart';
import '../components/shorten_history/shorten_history_empty_component.dart';
import '../components/shorten_history/shorten_history_failure_component.dart';
import '../components/shorten_history/shorten_history_success_component.dart';
import '../controllers/history_controller.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    required this.controller,
  });

  final HistoryController controller;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  HistoryController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (timeStamp) {
        init();
      },
    );
  }

  Future<void> init() async {
    await controller.init();
  }

  Future<void> onTapEntity(ShortenedUrlEntity entity) async {
    final result = await controller.runtimeRepository.copyToClipboard(
      entity.url,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.isFailure
                ? context.l10n.error_while_trying_to_copy_url
                : context.l10n.url_copied_successfully,
          ),
        ),
      );
    }

    if (result.isFailure) {
      result.failure.throwError();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.app_title),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          controller.shortenHistoryStore,
        ]),
        builder: (context, child) {
          return switch (controller.shortenHistoryStore.state) {
            ShortenHistoryStoreInitialState() => const Offstage(),
            ShortenHistoryStoreLoadingState() => const Center(
              child: CircularProgressIndicator(),
            ),
            ShortenHistoryStoreFailureState(:final failure) =>
              ShortenHistoryFailureComponent(
                failure: failure,
              ),
            ShortenHistoryStoreSuccessState(:final entities) =>
              ShortenHistoryComponent(
                entities: entities,
                onTap: onTapEntity,
              ),
            ShortenHistoryStoreEmptyState() =>
              const ShortenHistoryEmptyComponent(),
          };
        },
      ),
    );
  }
}

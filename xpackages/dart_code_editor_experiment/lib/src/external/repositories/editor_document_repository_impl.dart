import 'package:error_handler_with_result/error_handler_with_result.dart';

import '../../domain/dto/entities/editor_document_entity.dart';
import '../../domain/repositories/editor_document_repository.dart';

/// Nothing is cached yet, so every document starts empty with the caret at
/// the beginning. Later this reads a cache (through a datasource) without the
/// UI changing.
class EditorDocumentRepositoryImpl implements EditorDocumentRepository {
  const EditorDocumentRepositoryImpl();

  @override
  Future<Result<EditorDocumentEntity>> getLastDocument() async {
    try {
      return const Result.success(
        EditorDocumentEntity(text: '', caretLine: 0, caretColumn: 0),
      );
    } catch (e, s) {
      return Result.failureFromCatch(e, s);
    }
  }
}

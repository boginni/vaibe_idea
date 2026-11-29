import 'package:error_handler_with_result/error_handler_with_result.dart';

import '../dto/entities/editor_document_entity.dart';

abstract interface class EditorDocumentRepository {
  /// The document as it was last left (text and caret position).
  Future<Result<EditorDocumentEntity>> getLastDocument();
}

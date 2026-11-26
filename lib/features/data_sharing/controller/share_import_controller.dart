import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../domain/models/import/import_request.dart';
import '../domain/models/import/import_result.dart';
import '../domain/models/share/share_archive.dart';
import '../providers/share/share_archive_deserializer_provider.dart';
import '../providers/share/share_download_service_provider.dart';
import '../providers/share/share_lookup_service_provider.dart';
import '../providers/import/import_service_provider.dart';
import '../providers/validation/validation_service_provider.dart';

part 'share_import_controller.g.dart';

@riverpod
class ShareImportController extends _$ShareImportController {
  @override
  FutureOr<void> build() {}

  Future<ShareArchive> importFromShareId(
    String shareId,
  ) async {
    final lookup = ref.read(shareLookupServiceProvider);
    final download = ref.read(shareDownloadServiceProvider);
    final deserializer = ref.read(shareArchiveDeserializerProvider);
    final validator = ref.read(validationServiceProvider);
    final snapshot = await lookup.lookup(shareId);

    if (!snapshot.exists) {
      throw Exception(
        'Share link does not exist.',
      );
    }

    final data = snapshot.data();

    if (data == null) {
      throw Exception(
        'Invalid share link.',
      );
    }

    if (data['isRevoked'] == true) {
      throw Exception(
        'This share link has been revoked.',
      );
    }

    final expiresAt = data['expiresAt'];

    if (expiresAt != null) {
      final expiry = (expiresAt as dynamic).toDate() as DateTime;

      if (DateTime.now().isAfter(expiry)) {
        throw Exception(
          'This share link has expired.',
        );
      }
    }

    final storagePath = data['storagePath'] as String;

    final Map<String, dynamic> archiveJson;
    try {
      archiveJson = await download.downloadArchive(storagePath);
    } on FirebaseException catch (error) {
      if (!const {'unauthorized', 'storage/unauthorized'}.contains(error.code)) {
        rethrow;
      }
      throw StateError(
        'Storage denied the archive download. The link may no longer be '
        'active, or the Firebase Storage rules may need to be updated.',
      );
    }
    final archive = deserializer.deserialize(archiveJson);
    final validation = validator.validateArchive(archive);

    if (!validation.isValid) {
      throw Exception(
        validation.errors.join('\n'),
      );
    }

    return archive;
  }

  Future<ImportResult> importArchive(
    ShareArchive archive, {
    required String userId,
    required void Function() ensureSessionCurrent,
  }) {
    ensureSessionCurrent();
    return ref
        .read(
          importServiceProvider,
        )
        .import(
          ImportRequest(
            userId: userId,
            archive: archive,
          ),
          ensureSessionCurrent: ensureSessionCurrent,
        );
  }
}

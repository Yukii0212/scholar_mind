import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:scholar_mind/features/data_sharing/providers/share/share_link_service_provider.dart';
import 'package:scholar_mind/features/data_sharing/providers/share/share_upload_service_provider.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/share/share_expiry.dart';
import '../../domain/models/share/share_result.dart';
import '../../services/share_link_service.dart';
import '../../services/share_resource_summary.dart';
import 'export_request_provider.dart';
import 'export_service_provider.dart';

part 'export_controller.g.dart';

@riverpod
class ExportController extends _$ExportController {
  @override
  FutureOr<void> build() {}

  Future<ShareResult?> generateShare({
    required ShareExpiry expiry,
    required String userId,
    required void Function() ensureSessionCurrent,
    String? shareId,
    void Function(String message)? onProgress,
  }) async {
    ensureSessionCurrent();
    final request = ref.read(
      exportRequestProvider,
    );

    if (request == null) {
      return null;
    }

    if (request.userId != userId) {
      throw StateError('The export belongs to a different signed-in user.');
    }

    final resolvedShareId =
        '${ShareLinkService.directLinkPrefix}${shareId ?? const Uuid().v4()}';
    final uploadService = ref.read(shareUploadServiceProvider);
    final linkService = ref.read(shareLinkServiceProvider);

    ensureSessionCurrent();
    final archive = await ref.read(exportServiceProvider).export(
          request,
          shareId: resolvedShareId,
          onProgress: onProgress,
          ensureSessionCurrent: ensureSessionCurrent,
        );

    ensureSessionCurrent();
    onProgress?.call('Uploading share archive...');

    final storagePath = await uploadService.uploadArchive(
      userId: request.userId,
      shareId: resolvedShareId,
      archive: archive,
    );

    ensureSessionCurrent();
    onProgress?.call('Finalizing share link...');

    try {
      final result = await linkService.createLink(
        ownerId: request.userId,
        storagePath: storagePath,
        expiry: expiry,
        resourceCounts: summarizeResources(archive.resources),
      );

      ensureSessionCurrent();
      return result;
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      throw StateError(
        'The archive uploaded, but Firestore denied publishing the link. '
        'Check that the current Firestore rules are deployed.',
      );
    }
  }
}

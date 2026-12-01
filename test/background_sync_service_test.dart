import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:scholar_mind/core/services/background_sync_service.dart';
import 'package:scholar_mind/features/notes/domain/library_folder.dart';
import 'package:scholar_mind/features/notes/domain/note_category.dart';
import 'package:scholar_mind/features/notes/domain/note_item.dart';

void main() {
  test('startup caches active files and expires archived descendants',
      () async {
    var now = DateTime(2026, 11, 26);
    final notes = StreamController<List<NoteItem>>();
    final folders = StreamController<List<LibraryFolder>>();
    final cached = <String>[];
    final evicted = <String>{};
    final sync = BackgroundSyncService(
      now: () => now,
      cacheNote: (note, isCurrent) async {
        if (isCurrent()) cached.add(note.id);
      },
      evictNote: (note, isCurrent) async {
        if (isCurrent()) evicted.add(note.id);
      },
    );
    addTearDown(notes.close);
    addTearDown(folders.close);
    addTearDown(sync.stop);
    sync.start(
      userId: 'alice',
      notesStream: notes.stream,
      foldersStream: folders.stream,
    );

    final files = [
      _note('root', LibraryFolder.rootId, now),
      _note('regular', 'active', now),
      _note('nested', 'inside-archive', now),
      _note('trashed', 'inside-trash', now),
      _note('deleted', 'active', now, deleted: true),
      _note('internal', 'active', now, internal: true),
    ];
    final archiveDate = now;
    List<LibraryFolder> folderTree({bool archived = true}) => [
          _folder('active', LibraryFolder.rootId, now),
          _folder('archive', 'active', now,
              archivedAt: archived ? archiveDate : null),
          _folder('inside-archive', 'archive', now),
          _folder('trash', LibraryFolder.rootId, now, deleted: true),
          _folder('inside-trash', 'trash', now),
        ];

    notes.add(files);
    await pumpEventQueue();
    expect(cached, isEmpty);
    folders.add(folderTree());
    await pumpEventQueue();
    expect(cached, ['root', 'regular']);
    expect(evicted, {'trashed', 'deleted'});

    now = now.add(BackgroundSyncService.archiveRetention);
    folders.add(folderTree());
    await pumpEventQueue();
    expect(evicted, {'trashed', 'deleted', 'nested'});

    folders.add(folderTree(archived: false));
    await pumpEventQueue();
    expect(cached, ['root', 'regular', 'nested']);
  });

  test('stopping sync cancels a download before it can publish', () async {
    final download = Completer<bool Function()>();
    final sync = BackgroundSyncService(
      cacheNote: (_, isCurrent) async => download.complete(isCurrent),
    );
    addTearDown(sync.stop);
    sync.start(
      userId: 'alice',
      notesStream: Stream.value([
        _note('file', LibraryFolder.rootId, DateTime(2026, 11, 26)),
      ]),
      foldersStream: Stream.value(const []),
    );
    final isCurrent = await download.future;
    expect(isCurrent(), isTrue);
    await sync.stop();
    expect(isCurrent(), isFalse);
  });
}

NoteItem _note(
  String id,
  String folderId,
  DateTime now, {
  bool deleted = false,
  bool internal = false,
}) =>
    NoteItem(
      id: id,
      name: id,
      folderId: folderId,
      storagePath: 'users/alice/notes/$id/$id.pdf',
      extension: 'pdf',
      sizeBytes: 5,
      isInternal: internal,
      content: '',
      category: NoteCategory.lectureNotes,
      source: 'manual',
      isFavorite: false,
      isDeleted: deleted,
      cacheExpiresAt: deleted ? now : null,
      deletedAt: deleted ? now : null,
      createdAt: now,
      lockedBy: null,
      heartbeatAt: null,
      lockExpiresAt: null,
    );

LibraryFolder _folder(
  String id,
  String parentId,
  DateTime now, {
  DateTime? archivedAt,
  bool deleted = false,
}) =>
    LibraryFolder(
      id: id,
      name: id,
      parentId: parentId,
      isFavorite: false,
      isArchived: archivedAt != null,
      isDeleted: deleted,
      archivedAt: archivedAt,
      deletedAt: deleted ? now.subtract(const Duration(minutes: 1)) : null,
      createdAt: now,
      updatedAt: now,
    );

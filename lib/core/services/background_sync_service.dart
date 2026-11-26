import 'dart:async';

import '../../features/notes/domain/library_folder.dart';
import '../../features/notes/domain/note_item.dart';
import '../../features/notes/services/file_cache_service.dart';
import 'resource_manager.dart';

enum _CacheAction { keep, evict }

typedef _CacheKey = ({String storagePath, String fileName});

class BackgroundSyncService {
  BackgroundSyncService({
    Future<void> Function(NoteItem, bool Function())? cacheNote,
    Future<void> Function(NoteItem, bool Function())? evictNote,
    DateTime Function()? now,
    Duration retryInterval = const Duration(seconds: 30),
  })  : _cacheNote = cacheNote ?? _ensureCached,
        _evictNote = evictNote ?? _deleteCached,
        _now = now ?? DateTime.now,
        _retryInterval = retryInterval;

  static const archiveRetention = Duration(days: 1);

  final Future<void> Function(NoteItem, bool Function()) _cacheNote;
  final Future<void> Function(NoteItem, bool Function()) _evictNote;
  final DateTime Function() _now;
  final Duration _retryInterval;
  _CacheSession? _session;

  void start({
    required String userId,
    required Stream<List<NoteItem>> notesStream,
    required Stream<List<LibraryFolder>> foldersStream,
  }) {
    if (_session != null) return;

    final session = _CacheSession(userId);
    _session = session;
    session.notesSubscription = notesStream.listen((notes) {
      session.notes = {for (final note in notes) note.id: note};
      final keys = notes.map(_cacheKey).toSet();
      session.cached.removeWhere((key) => !keys.contains(key));
      _schedule(session);
    }, onError: (Object _) {});
    session.foldersSubscription = foldersStream.listen((folders) {
      session.folders = {for (final folder in folders) folder.id: folder};
      _schedule(session);
    }, onError: (Object _) {});
    session.timer = Timer.periodic(_retryInterval, (_) => _schedule(session));
  }

  Future<void> stop() async {
    final session = _session;
    _session = null;
    if (session == null) return;
    session.timer.cancel();
    await Future.wait([
      session.notesSubscription.cancel(),
      session.foldersSubscription.cancel(),
    ]);
  }

  void refresh() {
    final session = _session;
    if (session != null) _schedule(session);
  }

  void _schedule(_CacheSession session) {
    if (_session != session ||
        session.notes == null ||
        session.folders == null) {
      return;
    }
    session.pending = true;
    if (!session.running) unawaited(_reconcile(session));
  }

  Future<void> _reconcile(_CacheSession session) async {
    session.running = true;
    try {
      while (_session == session && session.pending) {
        session.pending = false;
        for (final note in session.notes!.values) {
          if (_session != session) return;
          final key = _cacheKey(note);
          final action = _action(session, note);
          if (action == null ||
              (action == _CacheAction.keep && session.cached.contains(key))) {
            continue;
          }

          bool isCurrent() {
            final latest = session.notes![note.id];
            return _session == session &&
                latest != null &&
                _cacheKey(latest) == key &&
                _action(session, latest) == action;
          }

          try {
            if (action == _CacheAction.keep) {
              await _cacheNote(note, isCurrent);
              if (isCurrent()) session.cached.add(key);
            } else {
              await _evictNote(note, () {
                return isCurrent() &&
                    !ResourceManager.isOpened(note.storagePath);
              });
              session.cached.remove(key);
            }
          } catch (_) {
            // Offline or interrupted downloads are retried on the next pass.
          }
        }
      }
    } finally {
      session.running = false;
    }
  }

  _CacheAction? _action(_CacheSession session, NoteItem note) {
    if (note.isInternal ||
        !note.storagePath.startsWith('users/${session.userId}/notes/')) {
      return null;
    }

    final now = _now();
    if (note.isDeleted) {
      final expiresAt = note.cacheExpiresAt ??
          (note.deletedAt ?? note.createdAt)
              .add(FileCacheService.cacheDeletionDelay);
      return now.isBefore(expiresAt) ? null : _CacheAction.evict;
    }

    var folderId = note.folderId;
    final visited = <String>{};
    var excluded = false;
    while (folderId != LibraryFolder.rootId && folderId.isNotEmpty) {
      final folder = session.folders![folderId];
      if (folder == null || !visited.add(folderId)) return null;
      if (folder.isArchived || folder.isDeleted) {
        excluded = true;
        final expiresAt = folder.isDeleted
            ? (folder.deletedAt ?? folder.updatedAt)
                .add(FileCacheService.cacheDeletionDelay)
            : (folder.archivedAt ?? folder.updatedAt).add(archiveRetention);
        if (!now.isBefore(expiresAt)) return _CacheAction.evict;
      }
      folderId = folder.parentId;
    }
    return excluded ? null : _CacheAction.keep;
  }

  static _CacheKey _cacheKey(NoteItem note) =>
      (storagePath: note.storagePath, fileName: note.displayFileName);

  static Future<void> _ensureCached(NoteItem note, bool Function() isCurrent) =>
      FileCacheService.ensureCacheExists(note, shouldStore: isCurrent);

  static Future<void> _deleteCached(NoteItem note, bool Function() isCurrent) =>
      FileCacheService.deleteCache(note, shouldDelete: isCurrent);
}

class _CacheSession {
  _CacheSession(this.userId);

  final String userId;
  final Set<_CacheKey> cached = {};
  Map<String, NoteItem>? notes;
  Map<String, LibraryFolder>? folders;
  late final StreamSubscription<List<NoteItem>> notesSubscription;
  late final StreamSubscription<List<LibraryFolder>> foldersSubscription;
  late final Timer timer;
  bool running = false;
  bool pending = false;
}

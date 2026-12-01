import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scholar_mind/features/notes/domain/library_folder.dart';
import 'package:scholar_mind/features/notes/domain/note_category.dart';
import 'package:scholar_mind/features/notes/domain/note_item.dart';
import 'package:scholar_mind/features/notes/screens/office_document_viewer_screen.dart';
import 'package:scholar_mind/features/notes/services/file_open_service.dart';

void main() {
  testWidgets('opening a PowerPoint note navigates to the in-app viewer',
      (tester) async {
    final note = NoteItem(
      id: 'slides',
      name: 'Lecture slides',
      folderId: LibraryFolder.rootId,
      storagePath: 'users/account/notes/slides/slides.pptx',
      extension: 'pptx',
      sizeBytes: 1024,
      isInternal: false,
      content: '',
      category: NoteCategory.lectureNotes,
      source: 'manual',
      isFavorite: false,
      isDeleted: false,
      cacheExpiresAt: null,
      deletedAt: null,
      createdAt: DateTime(2026, 1, 1),
      lockedBy: null,
      heartbeatAt: null,
      lockExpiresAt: null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => FileOpenService.openUploadedFile(context, note),
              child: const Text('Open presentation'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open presentation'));
    await tester.pumpAndSettle();

    expect(find.byType(OfficeDocumentViewerScreen), findsOneWidget);
    expect(find.text('Lecture slides.pptx'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('external opening is offered only after the preview fails',
      (tester) async {
    final fileUrl = Completer<String>();
    var externalOpens = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: OfficeDocumentViewerScreen(
          title: 'Lecture slides.pptx',
          loadFileUrl: () => fileUrl.future,
          onOpenExternally: () async {
            externalOpens++;
          },
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Open externally'), findsNothing);

    fileUrl.completeError(StateError('No connection'));
    await tester.pumpAndSettle();

    expect(externalOpens, 0);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Open externally'));
    expect(externalOpens, 1);
  });
}

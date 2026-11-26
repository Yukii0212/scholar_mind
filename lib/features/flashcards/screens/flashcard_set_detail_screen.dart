import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:gap/gap.dart';

import '../../../core/theme/app_design.dart';
import '../../auth/providers/auth_provider.dart';
import '../domain/flashcard_models.dart';
import '../providers/flashcard_provider.dart';
import 'flashcard_editor_screen.dart';
import 'flashcard_set_editor_screen.dart';
import 'flashcard_study_session_screen.dart';

class FlashcardSetDetailScreen extends ConsumerWidget {
  const FlashcardSetDetailScreen({
    super.key,
    required this.flashcardSet,
  });

  final FlashcardSet flashcardSet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flashcardSet =
        ref.watch(flashcardSetProvider(this.flashcardSet.id)).valueOrNull ??
            this.flashcardSet;
    final cardsAsync = ref.watch(flashcardsProvider(flashcardSet.id));
    final userId = ref.watch(activeUserProvider)?.uid;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: SpeedDial(
        icon: Icons.add,
        activeIcon: Icons.close,
        spacing: 12,
        children: [
          SpeedDialChild(
            child: const Icon(Icons.style_outlined),
            label: 'Add Flashcard',
            onTap: userId == null
                ? null
                : () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      FlashcardEditorScreen(flashcardSet: flashcardSet),
                ),
              );
            },
          ),
        ],
      ),
      appBar: AppBar(
        title: Text(flashcardSet.name),
        actions: [
          IconButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    FlashcardSetEditorScreen(flashcardSet: flashcardSet),
              ),
            ),
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit set',
          ),
        ],
      ),
      body: ScholarScaffoldBackground(
        child: SafeArea(
          top: false,
          child: cardsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) =>
                Center(child: Text('Unable to load flashcards: $error')),
            data: (cards) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 112),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SetHero(flashcardSet: flashcardSet, cards: cards),
                      const Gap(16),
                      _ActionPanel(flashcardSet: flashcardSet, cards: cards),
                      const Gap(16),
                      ScholarPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ScholarSectionHeader(
                              title: 'Flashcards (${cards.length})',
                              subtitle:
                                  'Front and back content remains editable',
                            ),
                            const Gap(14),
                            if (cards.isEmpty)
                              const Text('No flashcards yet.')
                            else
                              Column(
                                children: [
                                  for (var i = 0; i < cards.length; i++) ...[
                                    _CardRow(
                                      flashcardSet: flashcardSet,
                                      card: cards[i],
                                      index: i + 1,
                                    ),
                                    if (i != cards.length - 1) const Gap(10),
                                  ],
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SetHero extends StatelessWidget {
  const _SetHero({
    required this.flashcardSet,
    required this.cards,
  });

  final FlashcardSet flashcardSet;
  final List<Flashcard> cards;

  @override
  Widget build(BuildContext context) {
    final palette = context.scholarPalette;

    return ScholarPanel(
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          ScholarIconBadge(
            icon: flashcardSet.generationMethod ==
                    FlashcardGenerationMethod.aiGenerated
                ? Icons.auto_awesome_rounded
                : Icons.style_outlined,
            size: 64,
          ),
          const Gap(16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  flashcardSet.name,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                ),
                const Gap(8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Pill('${cards.length} flashcards'),
                    _Pill(flashcardSet.generationMethod.label),
                    if (flashcardSet.sourceReference != null)
                      _Pill(flashcardSet.sourceReference!),
                    for (final tag in flashcardSet.tags.take(3)) _Pill(tag),
                  ],
                ),
                if ((flashcardSet.description ?? '').trim().isNotEmpty) ...[
                  const Gap(12),
                  Text(
                    flashcardSet.description!.trim(),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: palette.textMuted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionPanel extends StatelessWidget {
  const _ActionPanel({
    required this.flashcardSet,
    required this.cards,
  });

  final FlashcardSet flashcardSet;
  final List<Flashcard> cards;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: cards.isEmpty
            ? null
            : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => FlashcardStudySessionScreen(
                      flashcardSet: flashcardSet,
                      cards: cards,
                    ),
                  ),
                ),
        icon: const Icon(Icons.play_arrow_rounded),
        label: const Text('Start Study Session'),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _CardRow extends ConsumerWidget {
  const _CardRow({
    required this.flashcardSet,
    required this.card,
    required this.index,
  });

  final FlashcardSet flashcardSet;
  final Flashcard card;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.scholarPalette;
    final userId = ref.watch(activeUserProvider)?.uid;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.panelStrong.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: palette.stroke),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: palette.brandStart.withValues(alpha: 0.32),
            child: Text('$index'),
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.front,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const Gap(6),
                Row(
                  children: [
                    Icon(
                      Icons.visibility_off_outlined,
                      size: 14,
                      color: palette.textMuted,
                    ),
                    const Gap(6),
                    Expanded(
                      child: Text(
                          'Answer hidden',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: palette.textMuted),
                      ),
                    ),
                  ],
                )
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => FlashcardEditorScreen(
                  flashcardSet: flashcardSet,
                  card: card,
                ),
              ),
            ),
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit flashcard',
          ),
          IconButton(
            onPressed: userId == null
                ? null
                : () => ref.read(flashcardRepositoryProvider).deleteCard(
                      userId: userId,
                      setId: flashcardSet.id,
                      cardId: card.id,
                    ),
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: 'Delete flashcard',
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.scholarPalette;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: palette.brandStart.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: palette.brandEnd,
              fontWeight: FontWeight.w800,
            ),
      ),
    );
  }
}

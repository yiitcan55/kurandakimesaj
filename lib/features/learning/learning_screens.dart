import 'dart:math';

import 'package:flutter/material.dart';
import '../../ui/core/app_icons.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/local/app_database.dart';
import '../../data/repositories.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';

final miraclesProvider = FutureProvider<List<Miracle>>(
  (ref) => ref.read(contentRepositoryProvider).miracles(),
);
final storiesProvider = FutureProvider<List<Story>>(
  (ref) => ref.read(contentRepositoryProvider).stories(),
);
final tajweedProvider = FutureProvider<List<TajweedLesson>>(
  (ref) => ref.read(contentRepositoryProvider).tajweed(),
);

// ── Kuran Mucizeleri ────────────────────────────────────────────────────────

class MiraclesScreen extends ConsumerWidget {
  const MiraclesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(miraclesProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: "Kur'an Mucizeleri"),
            Expanded(
              child: async.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => EmptyState(
                  icon: PhosphorIconsRegular.warningCircle,
                  message: '$e',
                ),
                data: (items) {
                  final cats = <String>{
                    for (final m in items) m.category,
                  }.toList();
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    children: [
                      for (final c in cats) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            c,
                            style: AppTypography.display(size: 20),
                          ),
                        ),
                        for (final m in items.where((m) => m.category == c))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: AppCard(
                              onTap: () => _showText(context, m.title, m.body),
                              child: Row(
                                children: [
                                  const IconTile(
                                    icon: PhosphorIconsRegular.flask,
                                    size: 40,
                                    iconSize: 20,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Text(
                                      m.title,
                                      style: AppTypography.body(
                                        size: 15.5,
                                        weight: FontWeight.w600,
                                        color: AppColors.cream,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    PhosphorIconsRegular.caretRight,
                                    color: AppColors.muted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Peygamber Kıssaları ─────────────────────────────────────────────────────

class StoriesScreen extends ConsumerWidget {
  const StoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(storiesProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: 'Peygamber Kıssaları'),
            Expanded(
              child: async.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => EmptyState(
                  icon: PhosphorIconsRegular.warningCircle,
                  message: '$e',
                ),
                data: (items) => ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  children: [
                    for (final s in items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          onTap: () => _showText(context, s.title, s.body),
                          child: Row(
                            children: [
                              const IconTile(
                                icon: PhosphorIconsRegular.scroll,
                                size: 40,
                                iconSize: 20,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.title,
                                      style: AppTypography.body(
                                        size: 16,
                                        weight: FontWeight.w600,
                                        color: AppColors.cream,
                                      ),
                                    ),
                                    Text(
                                      '${s.summary} · ${s.readMinutes} dk',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.body(
                                        size: 12.5,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                PhosphorIconsRegular.caretRight,
                                color: AppColors.muted,
                              ),
                            ],
                          ),
                        ),
                      ).animate().fadeIn(duration: AppDurations.fast),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Tecvid Dersleri (PRO) ───────────────────────────────────────────────────

class TajweedScreen extends ConsumerWidget {
  const TajweedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(tajweedProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppHeader(title: 'Tecvid Dersleri'),
            Expanded(
              child: async.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => EmptyState(
                  icon: PhosphorIconsRegular.warningCircle,
                  message: '$e',
                ),
                data: (lessons) => ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _startQuiz(context, lessons),
                      icon: const Icon(PhosphorIconsRegular.question),
                      label: const Text('Mini Quiz başlat'),
                    ),
                    const SizedBox(height: 14),
                    for (final l in lessons)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          onTap: () => _showLesson(context, l),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l.title,
                                style: AppTypography.body(
                                  size: 16,
                                  weight: FontWeight.w700,
                                  color: AppColors.cream,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                l.rule,
                                style: AppTypography.body(
                                  size: 13.5,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showLesson(BuildContext context, TajweedLesson l) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          padding: EdgeInsets.fromLTRB(24, 8, 24, sheetBottomPadding(ctx, 32)),
          children: [
            Text(l.title, style: AppTypography.display(size: 24)),
            const SizedBox(height: 6),
            Text(
              l.rule,
              style: AppTypography.body(size: 15, color: AppColors.goldInk),
            ),
            const SizedBox(height: 16),
            AyetFrame(arabic: l.example, fontSize: 24),
            const SizedBox(height: 16),
            Text(
              l.body,
              style: AppTypography.body(size: 16, color: AppColors.cream),
            ),
          ],
        ),
      ),
    );
  }

  void _startQuiz(BuildContext context, List<TajweedLesson> lessons) {
    if (lessons.length < 4) return;
    showDialog<void>(
      context: context,
      builder: (_) => TajweedQuizDialog(lessons: lessons),
    );
  }
}

void _showText(BuildContext context, String title, String body) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(24, 8, 24, sheetBottomPadding(ctx, 32)),
        children: [
          Text(title, style: AppTypography.display(size: 24)),
          const SizedBox(height: 14),
          Text(
            body,
            style: AppTypography.body(size: 16, color: AppColors.cream),
          ),
        ],
      ),
    ),
  );
}

/// Tecvid sınavı: tüm derslerden rastgele (tekrarsız) en çok 6 soru; yanlış
/// şıklar diğer derslerden rastgele seçilir. Soru, başlığı ele vermemek için
/// kural metni yerine Arapça örnekten sorulur.
@visibleForTesting
class TajweedQuizDialog extends StatefulWidget {
  const TajweedQuizDialog({super.key, required this.lessons, this.random});
  final List<TajweedLesson> lessons;
  final Random? random;
  @override
  State<TajweedQuizDialog> createState() => _TajweedQuizDialogState();
}

class _TajweedQuizDialogState extends State<TajweedQuizDialog> {
  int _i = 0;
  int _score = 0;
  bool _answered = false;
  String? _picked;
  late final List<({TajweedLesson lesson, List<String> options})> _questions;

  @override
  void initState() {
    super.initState();
    final rnd = widget.random ?? Random();
    final lessons = widget.lessons;
    final picked = ([...lessons]..shuffle(rnd)).take(6);
    _questions = [
      for (final l in picked)
        (
          lesson: l,
          options: ([
            l.title,
            ...([
              ...lessons.where((x) => x.title != l.title),
            ]..shuffle(rnd)).take(3).map((x) => x.title),
          ]..shuffle(rnd)),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final count = _questions.length;
    final lesson = _questions[_i].lesson;
    final shuffled = _questions[_i].options;

    return AlertDialog(
      title: Text(
        'Soru ${_i + 1} / $count',
        style: AppTypography.display(size: 20),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Bu örnek hangi tecvid kuralına girer?',
            style: AppTypography.body(size: 14, color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          // Arapça örnek: Amiri Quran + RTL (domain kuralı #2).
          Directionality(
            textDirection: TextDirection.rtl,
            child: SizedBox(
              width: double.infinity,
              child: Text(
                lesson.example,
                textAlign: TextAlign.center,
                style: arabicStyle(size: 26),
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (final o in shuffled)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              // Sure Quiz ile aynı doğru/yanlış geri bildirimi (eskiden
              // GoldChip seçilmeden geçiyordu, kullanıcı sonucu görmüyordu).
              child: _ChoiceButton(
                label: o,
                state: !_answered
                    ? null
                    : (o == lesson.title
                          ? true
                          : (o == _picked ? false : null)),
                onTap: _answered
                    ? null
                    : () {
                        final navigator = Navigator.of(context);
                        final messenger = ScaffoldMessenger.of(context);
                        setState(() {
                          _answered = true;
                          _picked = o;
                          if (o == lesson.title) _score++;
                        });
                        Future<void>.delayed(
                          const Duration(milliseconds: 700),
                          () {
                            if (!mounted) return;
                            if (_i + 1 >= count) {
                              navigator.pop();
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Quiz bitti! Skor: $_score / $count',
                                  ),
                                ),
                              );
                            } else {
                              setState(() {
                                _i++;
                                _answered = false;
                                _picked = null;
                              });
                            }
                          },
                        );
                      },
              ),
            ),
        ],
      ),
    );
  }
}

// ── Sure Bilgisi Quiz ────────────────────────────────────────────────────────

/// Sure quiz soru tipleri.
enum _QuizType {
  orderToName,
  nameToVerseCount,
  nameToRevelation,
  nameToMeaning,
}

/// Tek bir quiz sorusu.
class _Question {
  const _Question({
    required this.prompt,
    required this.correctAnswer,
    required this.choices,
    required this.type,
  });

  final String prompt;
  final String correctAnswer;
  final List<String> choices; // 4 şık, karışık sırada
  final _QuizType type;
}

/// SharedPreferences anahtarı.
const _kHighScoreKey = 'surah_quiz_high_score';

final _surahsForQuizProvider = FutureProvider<List<Surah>>(
  (ref) => ref.read(contentRepositoryProvider).surahs(),
);

class SurahQuizScreen extends ConsumerStatefulWidget {
  const SurahQuizScreen({super.key});

  @override
  ConsumerState<SurahQuizScreen> createState() => _SurahQuizScreenState();
}

class _SurahQuizScreenState extends ConsumerState<SurahQuizScreen> {
  // Ekran aşamaları: 'start' | 'quiz' | 'result'
  String _phase = 'start';

  List<_Question> _questions = [];
  int _current = 0;
  int _score = 0;
  String? _selectedChoice; // kullanıcının seçtiği şık
  bool _answered = false;
  int _highScore = 0;

  // Yanlış cevaplanan soruların özeti
  final List<({String prompt, String correct, String selected})> _wrongs = [];

  @override
  void initState() {
    super.initState();
    _loadHighScore();
  }

  Future<void> _loadHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() => _highScore = prefs.getInt(_kHighScoreKey) ?? 0);
    }
  }

  Future<void> _saveHighScore(int score) async {
    final prefs = await SharedPreferences.getInstance();
    final current = prefs.getInt(_kHighScoreKey) ?? 0;
    if (score > current) {
      await prefs.setInt(_kHighScoreKey, score);
      if (mounted) setState(() => _highScore = score);
    }
  }

  /// 114 sure listesinden 10 soru üretir.
  List<_Question> _buildQuestions(List<Surah> surahs) {
    final rng = Random();
    final shuffled = [...surahs]..shuffle(rng);

    // Her soru tipi için kullanılacak sure listesi (döngü)
    int idx = 0;
    Surah nextSurah() => shuffled[idx++ % shuffled.length];

    final questions = <_Question>[];

    // Tip dağılımı: 3 adet orderToName, 3 adet nameToVerseCount,
    //               2 adet nameToRevelation, 2 adet nameToMeaning
    final plan = [
      _QuizType.orderToName,
      _QuizType.orderToName,
      _QuizType.orderToName,
      _QuizType.nameToVerseCount,
      _QuizType.nameToVerseCount,
      _QuizType.nameToVerseCount,
      _QuizType.nameToRevelation,
      _QuizType.nameToRevelation,
      _QuizType.nameToMeaning,
      _QuizType.nameToMeaning,
    ]..shuffle(rng);

    for (final type in plan) {
      final surah = nextSurah();
      _Question? q;

      switch (type) {
        case _QuizType.orderToName:
          // "Kur'an'ın X. suresi hangisidir?"
          final correct = surah.nameTr;
          final wrongs = _pickWrong(surahs, surah, (s) => s.nameTr, rng);
          final choices = ([correct, ...wrongs])..shuffle(rng);
          q = _Question(
            type: type,
            prompt: "Kur'an'ın ${surah.number}. suresi hangisidir?",
            correctAnswer: correct,
            choices: choices,
          );

        case _QuizType.nameToVerseCount:
          // "X suresi kaç ayettir?"
          final correct = '${surah.ayahCount}';
          final wrongs = _pickWrong(
            surahs,
            surah,
            (s) => '${s.ayahCount}',
            rng,
          );
          final choices = ([correct, ...wrongs])..shuffle(rng);
          q = _Question(
            type: type,
            prompt: '${surah.nameTr} suresi kaç ayettir?',
            correctAnswer: correct,
            choices: choices,
          );

        case _QuizType.nameToRevelation:
          // "X suresi nerede indi?"
          final correct = surah.revelation; // "Mekki" | "Medeni"
          const options = ['Mekki', 'Medeni'];
          q = _Question(
            type: type,
            prompt: '${surah.nameTr} suresi nerede indi?',
            correctAnswer: correct,
            choices: List<String>.from(options)..shuffle(rng),
          );

        case _QuizType.nameToMeaning:
          // "X suresinin anlamı nedir?"
          final correct = surah.meaning;
          final wrongs = _pickWrong(surahs, surah, (s) => s.meaning, rng);
          final choices = ([correct, ...wrongs])..shuffle(rng);
          q = _Question(
            type: type,
            prompt: '${surah.nameTr} suresinin anlamı nedir?',
            correctAnswer: correct,
            choices: choices,
          );
      }

      questions.add(q);
    }

    return questions;
  }

  /// Doğru cevap dışından 3 farklı yanlış şık seçer.
  List<String> _pickWrong(
    List<Surah> all,
    Surah exclude,
    String Function(Surah) extract,
    Random rng,
  ) {
    final pool =
        all
            .where((s) => s.number != exclude.number)
            .map(extract)
            .toSet()
            .toList()
          ..shuffle(rng);
    return pool.take(3).toList();
  }

  void _startQuiz(List<Surah> surahs) {
    final qs = _buildQuestions(surahs);
    setState(() {
      _questions = qs;
      _current = 0;
      _score = 0;
      _selectedChoice = null;
      _answered = false;
      _wrongs.clear();
      _phase = 'quiz';
    });
  }

  void _selectChoice(String choice) {
    if (_answered) return;
    final q = _questions[_current];
    final isCorrect = choice == q.correctAnswer;
    setState(() {
      _selectedChoice = choice;
      _answered = true;
      if (isCorrect) {
        _score++;
      } else {
        _wrongs.add((
          prompt: q.prompt,
          correct: q.correctAnswer,
          selected: choice,
        ));
      }
    });
  }

  void _next() {
    if (_current + 1 >= _questions.length) {
      // Quiz bitti
      _saveHighScore(_score);
      setState(() => _phase = 'result');
    } else {
      setState(() {
        _current++;
        _selectedChoice = null;
        _answered = false;
      });
    }
  }

  void _restart() {
    setState(() => _phase = 'start');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: switch (_phase) {
          'quiz' => _buildQuizPhase(),
          'result' => _buildResultPhase(),
          _ => _buildStartPhase(),
        },
      ),
    );
  }

  // ── Başlangıç ekranı ─────────────────────────────────────────────────────

  Widget _buildStartPhase() {
    final async = ref.watch(_surahsForQuizProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppHeader(title: 'Sure Quiz'),
        Expanded(
          child: async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => EmptyState(
              icon: PhosphorIconsRegular.warningCircle,
              message: '$e',
            ),
            data: (surahs) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const IconTile(
                    icon: PhosphorIconsRegular.question,
                    size: 64,
                    iconSize: 30,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Sure Bilgisi Testi',
                    style: AppTypography.display(size: 26),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '10 soruda sure adları, ayet sayıları, iniş yerleri ve anlamlarını test edin.',
                    style: AppTypography.body(size: 15, color: AppColors.muted),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 32),
                  if (_highScore > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.goldFaint,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            PhosphorIconsRegular.trophy,
                            color: AppColors.goldInk,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'En yüksek skor: $_highScore / 10',
                            style: AppTypography.body(
                              size: 15,
                              weight: FontWeight.w600,
                              color: AppColors.cream,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                  FilledButton.icon(
                    onPressed: surahs.length >= 4
                        ? () => _startQuiz(surahs)
                        : null,
                    icon: const Icon(PhosphorIconsFill.play),
                    label: const Text('Quiz\'e Başla'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ── Quiz ekranı ──────────────────────────────────────────────────────────

  Widget _buildQuizPhase() {
    final q = _questions[_current];
    final total = _questions.length;
    final progress = (_current + (_answered ? 1 : 0)) / total;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppHeader(title: 'Sure Quiz'),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Soru ${_current + 1}/$total',
                    style: AppTypography.body(
                      size: 13,
                      color: AppColors.muted,
                      weight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Skor: $_score',
                    style: AppTypography.body(
                      size: 13,
                      color: AppColors.goldInk,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 6,
                  backgroundColor: AppColors.goldFaint,
                  color: AppColors.gold,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Soru kartı
                AppCard(
                  child: Text(
                    q.prompt,
                    style: AppTypography.body(
                      size: 17,
                      weight: FontWeight.w600,
                      color: AppColors.cream,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ).animate().fadeIn(duration: AppDurations.fast),
                const SizedBox(height: 16),

                // 4 şık butonu
                for (final choice in q.choices) ...[
                  _ChoiceButton(
                    label: choice,
                    state: _choiceState(choice, q.correctAnswer),
                    onTap: _answered ? null : () => _selectChoice(choice),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 6),

                // "İleri" butonu — sadece seçim yapıldıktan sonra görünür
                if (_answered)
                  FilledButton(
                    onPressed: _next,
                    child: Text(
                      _current + 1 >= total ? 'Sonuçları Gör' : 'İleri',
                    ),
                  ).animate().fadeIn(duration: AppDurations.fast),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Şık buton durumu: null = seçilmemiş, true = doğru, false = yanlış.
  bool? _choiceState(String choice, String correctAnswer) {
    if (!_answered) return null;
    if (choice == correctAnswer) return true;
    if (choice == _selectedChoice) return false;
    return null; // diğerleri nötr
  }

  // ── Sonuç ekranı ─────────────────────────────────────────────────────────

  Widget _buildResultPhase() {
    final isNewRecord = _score > 0 && _score >= _highScore;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppHeader(title: 'Sonuç'),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              children: [
                const SizedBox(height: 24),
                // Skor dairesi
                Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.gold, width: 3),
                    color: AppColors.emerald850,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('$_score', style: AppTypography.display(size: 42)),
                      Text(
                        '/ ${_questions.length}',
                        style: AppTypography.body(
                          size: 16,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ).animate().scale(duration: AppDurations.normal),
                const SizedBox(height: 16),

                if (isNewRecord)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        PhosphorIconsRegular.trophy,
                        color: AppColors.goldInk,
                        size: 22,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Yeni Rekor!',
                        style: AppTypography.body(
                          size: 17,
                          weight: FontWeight.w700,
                          color: AppColors.goldInk,
                        ),
                      ),
                    ],
                  ).animate().fadeIn(),

                const SizedBox(height: 8),
                Text(
                  _resultMessage(_score, _questions.length),
                  style: AppTypography.body(size: 15, color: AppColors.muted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),

                // Yanlışların özeti
                if (_wrongs.isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Yanlış Cevaplarınız',
                      style: AppTypography.display(size: 18),
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final w in _wrongs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              w.prompt,
                              style: AppTypography.body(
                                size: 13.5,
                                color: AppColors.muted,
                                weight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Icon(
                                  PhosphorIconsFill.checkCircle,
                                  color: AppColors.correct,
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    w.correct,
                                    style: AppTypography.body(
                                      size: 14,
                                      color: AppColors.correct,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(
                                  PhosphorIconsFill.xCircle,
                                  color: AppColors.incorrect,
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    w.selected,
                                    style: AppTypography.body(
                                      size: 14,
                                      color: AppColors.incorrect,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                ],

                FilledButton.icon(
                  onPressed: _restart,
                  icon: const Icon(PhosphorIconsRegular.arrowClockwise),
                  label: const Text('Tekrar Dene'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _resultMessage(int score, int total) {
    final pct = score / total;
    if (pct == 1.0) return 'Mükemmel! Tüm soruları doğru cevapladınız.';
    if (pct >= 0.8) return 'Harika! Kur\'an bilginiz çok iyi.';
    if (pct >= 0.6) return 'İyi bir başlangıç, biraz daha çalışın.';
    if (pct >= 0.4) return 'Devam edin, her tekrar öğretir.';
    return 'Sureleri gözden geçirmeye ne dersiniz?';
  }
}

/// Şık butonu — seçim durumuna göre renk değiştirir.
class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.label,
    required this.state, // null=nötr, true=doğru, false=yanlış
    required this.onTap,
  });

  final String label;
  final bool? state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color border;
    final Color bg;
    final Color fg;

    switch (state) {
      case true:
        border = AppColors.correct;
        bg = AppColors.correct.withValues(alpha: 0.15);
        fg = AppColors.correct;
      case false:
        border = AppColors.incorrect;
        bg = AppColors.incorrect.withValues(alpha: 0.15);
        fg = AppColors.incorrect;
      case null:
        border = AppColors.muted.withValues(alpha: 0.35);
        bg = Colors.transparent;
        fg = AppColors.cream;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border, width: 1.5),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Text(
            label,
            style: AppTypography.body(
              size: 15,
              color: fg,
              weight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

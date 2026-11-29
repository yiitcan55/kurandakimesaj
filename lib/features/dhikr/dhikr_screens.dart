import 'dart:async';

import 'package:flutter/material.dart';
import '../../ui/core/app_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/backend_repositories.dart';
import '../../data/content_repository.dart';
import '../../data/local/app_database.dart' show CustomDhikr;
import '../../data/repositories.dart';
import '../../ui/core/painters.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../ui/core/widgets.dart';

/// Zikir hazır şablonu — (anahtar, etiket, arapça, hedef).
class DhikrPreset {
  const DhikrPreset(
    this.key,
    this.label,
    this.arabic,
    this.target, {
    this.customId,
  });

  /// Kullanıcının eklediği zikir; sayım anahtarı `custom_<id>`.
  factory DhikrPreset.custom(CustomDhikr d) => DhikrPreset(
    customKey(d.id),
    d.label,
    d.arabic ?? '',
    d.target,
    customId: d.id,
  );

  static String customKey(int id) => 'custom_$id';

  final String key;
  final String label;
  final String arabic; // boş olabilir (özel zikirde isteğe bağlı)
  final int target; // >= 1 (sayaç `~/` ve `%` kullanır)
  final int? customId;
  bool get isCustom => customId != null;
}

const List<DhikrPreset> kDhikrPresets = [
  DhikrPreset('subhanallah', 'Sübhânallâh', 'سُبْحَانَ اللَّهِ', 33),
  DhikrPreset('elhamdulillah', 'Elhamdülillâh', 'الْحَمْدُ لِلَّهِ', 33),
  DhikrPreset('allahuekber', 'Allâhü Ekber', 'اللَّهُ أَكْبَرُ', 33),
  DhikrPreset('estagfirullah', 'Estağfirullâh', 'أَسْتَغْفِرُ اللَّهَ', 100),
  DhikrPreset(
    'lailaheillallah',
    'Lâ ilâhe illâllâh',
    'لَا إِلَٰهَ إِلَّا اللَّهُ',
    100,
  ),
  DhikrPreset('salavat', 'Salavât', 'اللَّهُمَّ صَلِّ عَلَىٰ مُحَمَّدٍ', 100),
];

class DhikrState {
  const DhikrState({required this.preset, required this.count});
  final DhikrPreset preset;
  final int count;

  int get cycle => count ~/ preset.target;
  int get inCycle => count % preset.target;

  DhikrState copyWith({DhikrPreset? preset, int? count}) =>
      DhikrState(preset: preset ?? this.preset, count: count ?? this.count);
}

/// Zikirmatik ViewModel'ı — sayaç bellekte, her değişimde drift'e yazılır.
class DhikrController extends Notifier<DhikrState> {
  late DhikrRepository _repo;
  String get _today => DateFormat('yyyy-MM-dd').format(DateTime.now());

  @override
  DhikrState build() {
    _repo = ref.read(dhikrRepositoryProvider);
    _restore();
    return DhikrState(preset: kDhikrPresets.first, count: 0);
  }

  static const _presetKey = 'dhikr_last_preset';

  /// Son seçilen zikre dön (ana sayfa "Kaldığın Yerden Devam Et").
  /// Özel zikir silinmişse ilk hazır zikre düşülür.
  Future<void> _restore() async {
    final key = (await SharedPreferences.getInstance()).getString(_presetKey);
    final custom = key != null && key.startsWith('custom_')
        ? (await ref.read(customDhikrRepositoryProvider).all()).map(
            DhikrPreset.custom,
          )
        : const <DhikrPreset>[];
    await _load(
      [
        ...kDhikrPresets,
        ...custom,
      ].firstWhere((p) => p.key == key, orElse: () => kDhikrPresets.first),
    );
  }

  /// Son istenen yükleme kazanır: geç biten `_restore` veya önceki `select`
  /// sayımı, kullanıcının daha yeni seçimini ezmesin.
  int _loadSeq = 0;

  Future<void> _load(DhikrPreset p) async {
    final seq = ++_loadSeq;
    final c = await _repo.count(p.key, _today);
    if (seq != _loadSeq) return;
    state = DhikrState(preset: p, count: c);
  }

  void select(DhikrPreset p) {
    _load(p);
    SharedPreferences.getInstance().then((x) => x.setString(_presetKey, p.key));
  }

  Future<void> increment() async {
    HapticFeedback.lightImpact();
    final next = state.count + 1;
    state = state.copyWith(count: next);
    if (next % state.preset.target == 0) HapticFeedback.mediumImpact();
    await _repo.setCount(state.preset.key, _today, next);
    // Oturum açıksa buluta da yaz (offline-first; başarısızlık yutulur).
    unawaited(
      ref
          .read(syncRepositoryProvider)
          .pushDhikr(_today, state.preset.key, next),
    );
  }

  Future<void> reset() async {
    state = state.copyWith(count: 0);
    await _repo.setCount(state.preset.key, _today, 0);
  }

  /// Yeni özel zikir ekle ve hemen onu seç.
  Future<void> addCustom({
    required String label,
    String? arabic,
    required int target,
  }) async {
    final id = await ref
        .read(customDhikrRepositoryProvider)
        .add(label: label, arabic: arabic, target: target);
    select(
      DhikrPreset(
        DhikrPreset.customKey(id),
        label,
        arabic ?? '',
        target,
        customId: id,
      ),
    );
  }

  Future<void> updateCustom(
    DhikrPreset p, {
    required String label,
    String? arabic,
    required int target,
  }) async {
    await ref
        .read(customDhikrRepositoryProvider)
        .update(p.customId!, label: label, arabic: arabic, target: target);
    if (state.preset.key == p.key) {
      state = state.copyWith(
        preset: DhikrPreset(
          p.key,
          label,
          arabic ?? '',
          target,
          customId: p.customId,
        ),
      );
    }
  }

  /// Özel zikri sil; seçiliyse ilk hazır zikre geç. Sayım geçmişi
  /// (`DhikrCounters`) günlük toplam için korunur.
  Future<void> deleteCustom(DhikrPreset p) async {
    await ref.read(customDhikrRepositoryProvider).delete(p.customId!);
    if (state.preset.key == p.key) select(kDhikrPresets.first);
  }
}

/// Kullanıcının eklediği zikirler (canlı), hazır zikirlerin ardından gösterilir.
final customDhikrPresetsProvider = StreamProvider<List<DhikrPreset>>(
  (ref) => ref
      .watch(customDhikrRepositoryProvider)
      .watch()
      .map((rows) => rows.map(DhikrPreset.custom).toList(growable: false)),
);

final dhikrControllerProvider = NotifierProvider<DhikrController, DhikrState>(
  DhikrController.new,
);

/// Bugünkü toplam zikir akışı (canlı).
final dhikrDayTotalProvider = StreamProvider.family<int, String>(
  (ref, dateIso) => ref.watch(dhikrRepositoryProvider).watchDayTotal(dateIso),
);

class DhikrScreen extends ConsumerWidget {
  const DhikrScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(dhikrControllerProvider);
    final ctrl = ref.read(dhikrControllerProvider.notifier);
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final total = ref.watch(dhikrDayTotalProvider(today)).value ?? 0;
    final custom = ref.watch(customDhikrPresetsProvider).value ?? const [];

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            AppHeader(
              title: 'Zikirmatik',
              trailing: IconButton(
                tooltip: 'Sıfırla',
                icon: Icon(
                  PhosphorIconsRegular.arrowClockwise,
                  color: AppColors.goldInk,
                ),
                // Tek dokunuşla günün sayısı kayboluyordu → onay iste.
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Sayaç sıfırlansın mı?'),
                      content: const Text('Bugünkü zikir sayın sıfırlanacak.'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(false),
                          child: const Text('Vazgeç'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(true),
                          child: const Text('Sıfırla'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) ctrl.reset();
                },
              ),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: ctrl.increment,
                child: CenteredScrollBody(
                  builder: (context, maxHeight) {
                    final dial = CenteredScrollBody.dialSize(maxHeight, 250);
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (s.preset.arabic.isNotEmpty) ...[
                          Directionality(
                            textDirection: TextDirection.rtl,
                            child: Text(
                              s.preset.arabic,
                              textAlign: TextAlign.center,
                              style: arabicStyle(size: 30),
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        Text(
                          s.preset.label,
                          textAlign: TextAlign.center,
                          style: AppTypography.body(
                            size: 15,
                            color: AppColors.cream2,
                          ),
                        ),
                        if (s.preset.isCustom)
                          TextButton.icon(
                            key: const Key('dhikr_edit_custom'),
                            onPressed: () => _openDhikrSheet(
                              context,
                              ref,
                              existing: s.preset,
                            ),
                            icon: const Icon(
                              PhosphorIconsRegular.pencilSimple,
                              size: 16,
                            ),
                            label: const Text('Düzenle'),
                          ),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: dial,
                          height: dial,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CustomPaint(
                                size: Size(dial, dial),
                                painter: TasbihPainter(s.inCycle),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedCounter(
                                    value: s.inCycle,
                                    style: AppTypography.body(
                                      size: 46,
                                      weight: FontWeight.w700,
                                      color: AppColors.goldInk,
                                    ).copyWith(height: 1.1),
                                  ),
                                  Text(
                                    '/ ${s.preset.target}',
                                    style: AppTypography.body(
                                      size: 14,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ).animate().scale(
                          duration: AppDurations.normal,
                          curve: AppDurations.spring,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Tur: ${s.cycle}  ·  Bugün toplam: $total',
                          style: AppTypography.body(
                            size: 14,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Saymak için ekrana dokun',
                          style: AppTypography.body(
                            size: 12.5,
                            color: AppColors.muted2,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            // Sabit `SizedBox(height: 48)` yoktu: chip doğal yüksekliği 40.3px,
            // sistem yazı ölçeği ~1.4'te 48'i aşıp taşıyordu. Şerit artık
            // içeriğe göre yükseliyor; dokunma hedefini GoldChip garanti ediyor.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final p in [...kDhikrPresets, ...custom])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      // Özel zikre uzun bas → düzenle/sil.
                      child: GestureDetector(
                        onLongPress: p.isCustom
                            ? () => _openDhikrSheet(context, ref, existing: p)
                            : null,
                        child: GoldChip(
                          label: p.label,
                          selected: p.key == s.preset.key,
                          onTap: () => ctrl.select(p),
                        ),
                      ),
                    ),
                  GoldChip(
                    key: const Key('dhikr_add_custom'),
                    label: '+ Zikir ekle',
                    selected: false,
                    onTap: () => _openDhikrSheet(context, ref),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

// ── Özel zikir ekle / düzenle ────────────────────────────────────────────────

/// Sheet sonucu: kaydet (alanlarla) ya da sil.
typedef _DhikrFormResult = ({
  bool delete,
  String label,
  String? arabic,
  int target,
});

/// Ekle ([existing] null) veya düzenle/sil. Mantık notifier'da; sheet yalnız
/// girdiyi toplar.
Future<void> _openDhikrSheet(
  BuildContext context,
  WidgetRef ref, {
  DhikrPreset? existing,
}) async {
  final ctrl = ref.read(dhikrControllerProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  final result = await showModalBottomSheet<_DhikrFormResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _DhikrFormSheet(existing: existing),
  );
  if (result == null || !context.mounted) return;
  try {
    if (result.delete) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Zikir silinsin mi?'),
          content: Text('“${existing!.label}” listenden kaldırılacak.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Sil'),
            ),
          ],
        ),
      );
      if (ok == true) await ctrl.deleteCustom(existing!);
    } else if (existing == null) {
      await ctrl.addCustom(
        label: result.label,
        arabic: result.arabic,
        target: result.target,
      );
    } else {
      await ctrl.updateCustom(
        existing,
        label: result.label,
        arabic: result.arabic,
        target: result.target,
      );
    }
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Kaydedilemedi, tekrar deneyin.')),
    );
  }
}

class _DhikrFormSheet extends StatefulWidget {
  const _DhikrFormSheet({this.existing});
  final DhikrPreset? existing;

  @override
  State<_DhikrFormSheet> createState() => _DhikrFormSheetState();
}

class _DhikrFormSheetState extends State<_DhikrFormSheet> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.existing?.label);
  late final _arabic = TextEditingController(text: widget.existing?.arabic);
  late final _target = TextEditingController(
    text: '${widget.existing?.target ?? 33}',
  );

  @override
  void dispose() {
    _label.dispose();
    _arabic.dispose();
    _target.dispose();
    super.dispose();
  }

  InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    hintStyle: AppTypography.body(size: 14, color: AppColors.muted2),
    filled: true,
    fillColor: AppColors.emerald900,
    border: OutlineInputBorder(
      borderRadius: AppRadii.mdAll,
      borderSide: BorderSide(color: AppColors.line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: AppRadii.mdAll,
      borderSide: BorderSide(color: AppColors.line),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: AppRadii.mdAll,
      borderSide: BorderSide(color: AppColors.gold),
    ),
  );

  void _save() {
    if (!_form.currentState!.validate()) return;
    final arabic = _arabic.text.trim();
    Navigator.of(context).pop<_DhikrFormResult>((
      delete: false,
      label: _label.text.trim(),
      arabic: arabic.isEmpty ? null : arabic,
      target: int.parse(_target.text.trim()),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: sheetBottomPadding(context),
      ),
      child: Form(
        key: _form,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                editing ? 'Zikri düzenle' : 'Kendi zikrini ekle',
                style: AppTypography.display(size: 20),
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('dhikr_form_label'),
                controller: _label,
                autofocus: !editing,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                style: AppTypography.body(size: 15, color: AppColors.cream),
                decoration: _decoration('Zikir adı', hint: 'Örn. Hasbünallâh'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Bir ad yaz.' : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('dhikr_form_arabic'),
                controller: _arabic,
                maxLength: 120,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.right,
                style: arabicStyle(size: 22),
                decoration: _decoration('Arapça (isteğe bağlı)'),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const Key('dhikr_form_target'),
                controller: _target,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 5,
                style: AppTypography.body(size: 15, color: AppColors.cream),
                decoration: _decoration('Hedef sayı'),
                validator: (v) {
                  final n = int.tryParse(v?.trim() ?? '');
                  return (n == null || n < 1) ? 'En az 1 olmalı.' : null;
                },
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('dhikr_form_save'),
                onPressed: _save,
                child: Text(editing ? 'Kaydet' : 'Ekle ve başla'),
              ),
              if (editing) ...[
                const SizedBox(height: 4),
                TextButton.icon(
                  key: const Key('dhikr_form_delete'),
                  onPressed: () => Navigator.of(context).pop<_DhikrFormResult>((
                    delete: true,
                    label: '',
                    arabic: null,
                    target: 1,
                  )),
                  icon: const Icon(PhosphorIconsRegular.trash, size: 18),
                  label: const Text('Zikri sil'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ── Tesbihat — namaz sonrası 33-33-33 rehberli sayaç ───────────────────────

class _TesbihatPhase {
  const _TesbihatPhase(this.label, this.arabic, this.target);
  final String label;
  final String arabic;
  final int target;
}

const List<_TesbihatPhase> _kTesbihat = [
  _TesbihatPhase('Sübhânallâh', 'سُبْحَانَ اللَّهِ', 33),
  _TesbihatPhase('Elhamdülillâh', 'الْحَمْدُ لِلَّهِ', 33),
  _TesbihatPhase('Allâhü Ekber', 'اللَّهُ أَكْبَرُ', 33),
];

class TasbihatScreen extends StatefulWidget {
  const TasbihatScreen({super.key});
  @override
  State<TasbihatScreen> createState() => _TasbihatScreenState();
}

class _TasbihatScreenState extends State<TasbihatScreen> {
  int _phase = 0;
  int _count = 0;
  bool _done = false;

  void _tap() {
    if (_done) return;
    HapticFeedback.lightImpact();
    setState(() {
      _count++;
      if (_count >= _kTesbihat[_phase].target) {
        HapticFeedback.mediumImpact();
        if (_phase < _kTesbihat.length - 1) {
          _phase++;
          _count = 0;
        } else {
          _done = true;
        }
      }
    });
  }

  void _restart() => setState(() {
    _phase = 0;
    _count = 0;
    _done = false;
  });

  @override
  Widget build(BuildContext context) {
    final p = _kTesbihat[_phase];
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            AppHeader(
              title: 'Tesbihat',
              trailing: IconButton(
                tooltip: 'Baştan başla',
                icon: Icon(
                  PhosphorIconsRegular.arrowClockwise,
                  color: AppColors.goldInk,
                ),
                onPressed: _restart,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: List.generate(_kTesbihat.length, (i) {
                  final active = i <= _phase;
                  return Expanded(
                    child: Container(
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: active ? AppColors.gold : AppColors.line,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  );
                }),
              ),
            ),
            Expanded(
              child: _done
                  ? EmptyState(
                      icon: PhosphorIconsFill.checkCircle,
                      message:
                          'Tesbihat tamamlandı.\n33 Sübhânallâh · 33 Elhamdülillâh · 33 Allâhü Ekber',
                      action: FilledButton(
                        onPressed: _restart,
                        child: const Text('Yeniden başla'),
                      ),
                    )
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _tap,
                      child: CenteredScrollBody(
                        builder: (context, maxHeight) {
                          final dial = CenteredScrollBody.dialSize(
                            maxHeight,
                            200,
                          );
                          return Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '${_phase + 1} / ${_kTesbihat.length}',
                                style: AppTypography.eyebrow(),
                              ),
                              const SizedBox(height: 16),
                              Directionality(
                                textDirection: TextDirection.rtl,
                                child: Text(
                                  p.arabic,
                                  style: arabicStyle(size: 32),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                p.label,
                                style: AppTypography.display(size: 26),
                              ),
                              const SizedBox(height: 24),
                              SizedBox(
                                width: dial,
                                height: dial,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    CustomPaint(
                                      size: Size(dial, dial),
                                      painter: CircularProgressPainter(
                                        progress: _count / p.target,
                                        strokeWidth: 6,
                                      ),
                                    ),
                                    Text(
                                      '$_count',
                                      style: AppTypography.body(
                                        size: 38,
                                        weight: FontWeight.w700,
                                        color: AppColors.goldInk,
                                      ).copyWith(height: 1.1),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 24),
                              Text(
                                'Devam etmek için dokun',
                                style: AppTypography.body(
                                  size: 13,
                                  color: AppColors.muted2,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

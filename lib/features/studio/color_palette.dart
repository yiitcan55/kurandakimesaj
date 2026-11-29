import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../ui/core/app_icons.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';

/// Video Edit renk kartelası: popüler renkler, ~230 renklik palet, favoriler.

/// Arka planda en çok kullanılan renkler (koyu ağırlıklı; metin okunur kalsın).
const List<Color> kPopularBackgroundColors = [
  Color(0xFF000000), // siyah
  Color(0xFF1E1E1E), // antrasit
  Color(0xFF0B2A1C), // koyu yeşil
  Color(0xFF14532D), // zümrüt
  Color(0xFF0F1E46), // lacivert
  Color(0xFF0B1120), // gece mavisi
  Color(0xFF4A0E1C), // bordo
  Color(0xFF3B2416), // kahve
  Color(0xFFF5ECD7), // krem
  Color(0xFFFFFFFF), // beyaz
];

/// Metinde en çok kullanılan renkler.
const List<Color> kPopularTextColors = [
  Color(0xFFFFFFFF), // beyaz
  Color(0xFF000000), // siyah
  Color(0xFFE53935), // kırmızı
  Color(0xFFFFD54F), // sarı
  Color(0xFFD4AF37), // altın
  Color(0xFFFFF8E7), // krem
  Color(0xFF43A047), // yeşil
  Color(0xFF1E88E5), // mavi
  Color(0xFFFB8C00), // turuncu
  Color(0xFFEC407A), // pembe
];

/// Tam palet: 18 ton × 12 adım (açıktan koyuya, doygunluğu değişen) + 12 gri.
final List<Color> kAllColors = [
  for (var s = 0; s < 12; s++)
    for (var h = 0; h < 18; h++)
      HSLColor.fromAHSL(
        1,
        h * 20.0,
        // Açık uçta pastel, koyu uçta derin tonlar.
        0.45 + 0.5 * (s.isEven ? 1 : 0.7),
        0.92 - s * 0.075,
      ).toColor(),
  for (var g = 0; g < 12; g++) HSLColor.fromAHSL(1, 0, 0, 1 - g / 11).toColor(),
];

/// Favori renkler (arka plan ve metin için ortak), cihazda saklanır.
class FavoriteColorsNotifier extends Notifier<List<Color>> {
  static const _key = 'studio_favorite_colors';

  @override
  List<Color> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    List<String>? saved;
    try {
      saved = (await SharedPreferences.getInstance()).getStringList(_key);
    } catch (_) {
      return; // depolama yoksa (ör. test) favorisiz devam
    }
    if (!ref.mounted || saved == null) return;
    final loaded = [
      for (final s in saved)
        if (int.tryParse(s) case final v?) Color(v),
    ];
    // Yükleme bitmeden eklenen favori kaybolmasın.
    state = [...state, ...loaded.where((c) => !state.contains(c))];
  }

  bool isFavorite(Color c) => state.contains(c);

  Future<void> toggle(Color c) async {
    state = isFavorite(c) ? state.where((x) => x != c).toList() : [c, ...state];
    await (await SharedPreferences.getInstance()).setStringList(_key, [
      for (final c in state) '${c.toARGB32()}',
    ]);
  }
}

final favoriteColorsProvider =
    NotifierProvider<FavoriteColorsNotifier, List<Color>>(
      FavoriteColorsNotifier.new,
    );

/// Yatay şerit: favoriler → popüler renkler → "Tüm Renkler".
class ColorQuickRow extends ConsumerWidget {
  const ColorQuickRow({
    super.key,
    required this.popular,
    required this.selected,
    required this.onSelected,
    this.leading = const [],
    this.title = 'Renk seç',
  });

  final List<Color> popular;
  final Color? selected;
  final ValueChanged<Color> onSelected;

  /// Şeridin başına eklenecek düğmeler (ör. galeriden görsel/video).
  final List<Widget> leading;

  /// Tam palet sayfasının başlığı.
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favs = ref.watch(favoriteColorsProvider);
    final colors = [...favs, ...popular.where((c) => !favs.contains(c))];
    final inRow = selected != null && colors.contains(selected);
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          ...leading,
          // Paletten seçilmiş ve şeritte olmayan renk başta görünsün.
          if (selected != null && !inRow)
            ColorSwatchDot(color: selected!, selected: true, onTap: () {}),
          for (final c in colors)
            ColorSwatchDot(
              color: c,
              selected: c == selected,
              favorite: favs.contains(c),
              onTap: () => onSelected(c),
            ),
          Center(
            child: IconButton.outlined(
              key: const Key('studio_all_colors'),
              tooltip: 'Tüm Renkler',
              icon: const Icon(PhosphorIconsRegular.palette, size: 20),
              onPressed: () async {
                final c = await showColorPickerSheet(
                  context,
                  selected: selected,
                  title: title,
                );
                if (c != null) onSelected(c);
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Tek renk dairesi; dış dolgu 44px dokunma hedefini sağlar.
class ColorSwatchDot extends StatelessWidget {
  const ColorSwatchDot({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
    this.favorite = false,
    this.onLongPress,
    this.size = 34,
  });

  final Color color;
  final bool selected;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double size;

  @override
  Widget build(BuildContext context) {
    final onColor = color.computeLuminance() > 0.5
        ? Colors.black
        : Colors.white;
    return Semantics(
      button: true,
      selected: selected,
      label: favorite ? 'Favori renk' : 'Renk',
      child: InkResponse(
        onTap: onTap,
        onLongPress: onLongPress,
        radius: size * 0.75,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: AnimatedContainer(
            duration: AppDurations.fast,
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? AppColors.gold : AppColors.muted2,
                width: selected ? 2.5 : 1,
              ),
            ),
            child: favorite
                ? Icon(
                    PhosphorIconsFill.star,
                    size: size * 0.36,
                    color: onColor,
                  )
                : selected
                ? Icon(
                    PhosphorIconsRegular.check,
                    size: size * 0.42,
                    color: onColor,
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

/// Tam palet sayfası: favoriler + ~230 renk. Uzun basma favoriye ekler/çıkarır.
Future<Color?> showColorPickerSheet(
  BuildContext context, {
  Color? selected,
  String title = 'Renk seç',
}) => showModalBottomSheet<Color>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _ColorPickerSheet(selected: selected, title: title),
);

class _ColorPickerSheet extends ConsumerStatefulWidget {
  const _ColorPickerSheet({required this.selected, required this.title});
  final Color? selected;
  final String title;

  @override
  ConsumerState<_ColorPickerSheet> createState() => _ColorPickerSheetState();
}

class _ColorPickerSheetState extends ConsumerState<_ColorPickerSheet> {
  late Color? _current = widget.selected;

  @override
  Widget build(BuildContext context) {
    final favs = ref.watch(favoriteColorsProvider);
    final notifier = ref.read(favoriteColorsProvider.notifier);
    final current = _current;

    Widget dot(Color c) => ColorSwatchDot(
      color: c,
      size: 30,
      selected: c == current,
      favorite: favs.contains(c),
      onTap: () => Navigator.of(context).pop(c),
      onLongPress: () {
        setState(() => _current = c);
        notifier.toggle(c);
      },
    );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.92,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: AppTypography.display(size: 24),
                ),
              ),
              if (current != null)
                IconButton(
                  key: const Key('studio_favorite_toggle'),
                  tooltip: favs.contains(current)
                      ? 'Favorilerden çıkar'
                      : 'Favorilere ekle',
                  onPressed: () => notifier.toggle(current),
                  icon: Icon(
                    favs.contains(current)
                        ? PhosphorIconsFill.star
                        : PhosphorIconsRegular.star,
                    color: AppColors.gold,
                  ),
                ),
            ],
          ),
          Text(
            'Dokun: seç · Uzun bas: favorilere ekle/çıkar',
            style: AppTypography.body(size: 12.5, color: AppColors.muted),
          ),
          const SizedBox(height: 14),
          Text(
            'Favoriler',
            style: AppTypography.body(
              size: 14,
              weight: FontWeight.w700,
              color: AppColors.cream,
            ),
          ),
          const SizedBox(height: 6),
          if (favs.isEmpty)
            Text(
              'Henüz favori renk yok.',
              style: AppTypography.body(size: 13, color: AppColors.muted),
            )
          else
            Wrap(children: [for (final c in favs) dot(c)]),
          const SizedBox(height: 16),
          Text(
            'Tüm Renkler',
            style: AppTypography.body(
              size: 14,
              weight: FontWeight.w700,
              color: AppColors.cream,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(children: [for (final c in kAllColors) dot(c)]),
        ],
      ),
    );
  }
}

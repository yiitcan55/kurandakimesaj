import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../ui/core/app_icons.dart';
import '../../ui/core/theme/app_colors.dart';
import '../../ui/core/theme/app_theme.dart';
import '../../domain/turkish_text.dart';

/// Video Edit yazı tipleri — hepsi Google Fonts, hepsi Türkçe karakter
/// (latin-ext) destekli. Arapça metin bunlardan ETKİLENMEZ (her zaman Amiri).
const List<(String, String)> kStudioFonts = [
  ('DM Sans', 'Sade'),
  ('Inter', 'Sade'),
  ('Poppins', 'Sade'),
  ('Montserrat', 'Sade'),
  ('Raleway', 'Sade'),
  ('Nunito', 'Sade'),
  ('Lato', 'Sade'),
  ('Open Sans', 'Sade'),
  ('Josefin Sans', 'Sade'),
  ('Quicksand', 'Sade'),
  ('Work Sans', 'Sade'),
  ('Cormorant Garamond', 'Klasik'),
  ('Playfair Display', 'Klasik'),
  ('Lora', 'Klasik'),
  ('Merriweather', 'Klasik'),
  ('EB Garamond', 'Klasik'),
  ('Libre Baskerville', 'Klasik'),
  ('Crimson Pro', 'Klasik'),
  ('Cinzel', 'Klasik'),
  ('Alegreya', 'Klasik'),
  ('Spectral', 'Klasik'),
  ('Dancing Script', 'El Yazısı'),
  ('Great Vibes', 'El Yazısı'),
  ('Pacifico', 'El Yazısı'),
  ('Caveat', 'El Yazısı'),
  ('Satisfy', 'El Yazısı'),
  ('Sacramento', 'El Yazısı'),
  ('Parisienne', 'El Yazısı'),
  ('Bebas Neue', 'Dekoratif'),
  ('Oswald', 'Dekoratif'),
  ('Abril Fatface', 'Dekoratif'),
  ('Comfortaa', 'Dekoratif'),
];

/// Şeritte görünen ilk fontlar (her kategoriden).
const List<String> kQuickFonts = [
  'DM Sans',
  'Montserrat',
  'Playfair Display',
  'Cormorant Garamond',
  'Dancing Script',
  'Great Vibes',
  'Bebas Neue',
  'Cinzel',
];

/// Font yüklenemezse (çevrimdışı) Flutter varsayılan fonta düşer; çökmez.
TextStyle studioFont(String family, TextStyle base) {
  try {
    return GoogleFonts.getFont(family, textStyle: base);
  } catch (_) {
    return base;
  }
}

/// Yatay font şeridi + "Tüm Fontlar".
class FontQuickRow extends StatelessWidget {
  const FontQuickRow({
    super.key,
    required this.selected,
    required this.onSelected,
  });
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final fonts = [
      if (!kQuickFonts.contains(selected)) selected,
      ...kQuickFonts,
    ];
    return SizedBox(
      height: 64,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final f in fonts)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _FontChip(
                family: f,
                selected: f == selected,
                onTap: () => onSelected(f),
              ),
            ),
          Center(
            child: IconButton.outlined(
              key: const Key('studio_all_fonts'),
              tooltip: 'Tüm Fontlar',
              icon: const Icon(PhosphorIconsRegular.textAa, size: 20),
              onPressed: () async {
                final f = await showModalBottomSheet<String>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => _FontSheet(selected: selected),
                );
                if (f != null) onSelected(f);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _FontChip extends StatelessWidget {
  const _FontChip({
    required this.family,
    required this.selected,
    required this.onTap,
  });
  final String family;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: family,
      child: Material(
        color: selected ? AppColors.goldFaint : AppColors.emerald900,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? AppColors.gold : AppColors.line,
            width: selected ? 1.6 : 1.2,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 76,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ExcludeSemantics(
                  child: Text(
                    'Aa',
                    style: studioFont(
                      family,
                      TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w400,
                        color: AppColors.cream,
                      ),
                    ),
                  ),
                ),
                Text(
                  family,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body(size: 10, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FontSheet extends StatelessWidget {
  const _FontSheet({required this.selected});
  final String selected;

  @override
  Widget build(BuildContext context) {
    // Kategori başlıkları araya serpiştirilmiş düz liste → builder ile tembel
    // yükleme (font dosyaları yalnız ekrana gelince indirilir).
    final rows = <Object>[];
    String? cat;
    for (final (f, c) in kStudioFonts) {
      if (c != cat) rows.add(cat = c);
      rows.add((f,));
    }
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.92,
      builder: (context, scroll) => ListView.builder(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: rows.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('Yazı Tipi', style: AppTypography.display(size: 24)),
            );
          }
          final row = rows[i - 1];
          if (row is String) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(0, 16, 0, 6),
              child: Text(trUpper(row), style: AppTypography.eyebrow()),
            );
          }
          final family = (row as (String,)).$1;
          final isSel = family == selected;
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            selected: isSel,
            onTap: () => Navigator.of(context).pop(family),
            title: Text(
              'Sabredenlerle beraberdir',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: studioFont(
                family,
                TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w400,
                  color: AppColors.cream,
                ),
              ),
            ),
            subtitle: Text(
              family,
              style: AppTypography.body(size: 12, color: AppColors.muted),
            ),
            trailing: isSel
                ? Icon(PhosphorIconsRegular.check, color: AppColors.gold)
                : null,
          );
        },
      ),
    );
  }
}

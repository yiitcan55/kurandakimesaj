import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'app_icons.dart';

import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import '../../domain/turkish_text.dart';

/// Geri butonlu üst başlık + opsiyonel sağ aksiyon.
class AppHeader extends StatelessWidget {
  const AppHeader({
    super.key,
    required this.title,
    this.trailing,
    this.onBack,
    this.foreground,
    this.iconColor,
    this.ornament = true,
    this.illustration = false,
  });

  final String title;
  final Widget? trailing;
  final VoidCallback? onBack;

  /// Başlık altına ince süs çizgisi ([OrnamentDivider]). Varsayılan açık:
  /// tüm detay sayfaları Kur'an Okuma ile aynı başlık dilini taşır.
  final bool ornament;

  /// Sağ üstte soluk cami çizimi (dokunmaları engellemez).
  final bool illustration;

  /// Başlık rengi. `null` → temanın krem başlığı (bugünkü davranış).
  ///
  /// KENDİ sabit zeminini kuran ekranlar (Kur'an okuyucusunun sepya modu gibi)
  /// bunu geçmek ZORUNDA: global tema o zemini bilmez, koyu temada `cream`
  /// `#F3EADB`'ye döner ve sepya zemininin (`#F3EADB`) üstünde kaybolur.
  final Color? foreground;

  /// Geri butonu rengi. `null` → `AppColors.goldInk`. [trailing] kendi rengini
  /// kendi vermeli (M3 `IconButton` ambient `IconTheme`'i okumaz).
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.fromLTRB(8, ornament ? 14 : 8, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            // `go()` ile gelinen ekranda yığın boştur → blind `pop()`
            // "There is nothing to pop" fırlatır ve geri tuşu ölü kalır.
            onPressed:
                onBack ??
                () => context.canPop() ? context.pop() : context.go('/home'),
            tooltip: 'Geri',
            icon: Icon(PhosphorIconsRegular.caretLeft, size: 22),
            color: iconColor ?? AppColors.goldInk,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.display(
                    size: ornament ? 28 : 24,
                    color: foreground,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (ornament) ...[
                  const SizedBox(height: 6),
                  const OrnamentDivider(width: 120),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
    if (!illustration) return row;
    return Stack(
      children: [
        const Positioned(
          right: 0,
          top: 0,
          child: Illustration.mosqueHeader(width: 190),
        ),
        row,
      ],
    );
  }
}

/// Başlık altı süs: iki yana incelen çizgi + ortada küçük eşkenar dörtgen.
class OrnamentDivider extends StatelessWidget {
  const OrnamentDivider({super.key, this.width = 140, this.color});
  final double width;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: width,
      height: 10,
      child: CustomPaint(painter: _OrnamentPainter(color ?? AppColors.goldInk)),
    ),
  );
}

class _OrnamentPainter extends CustomPainter {
  _OrnamentPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final cx = size.width / 2;
    final line = Paint()
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: [
          color.withValues(alpha: 0),
          color,
          color,
          color.withValues(alpha: 0),
        ],
        stops: const [0, 0.35, 0.65, 1],
      ).createShader(Offset.zero & size);
    canvas.drawLine(Offset(0, cy), Offset(cx - 12, cy), line);
    canvas.drawLine(Offset(cx + 12, cy), Offset(size.width, cy), line);
    final dot = Paint()..color = color;
    canvas.drawCircle(Offset(cx - 9, cy), 1.6, dot);
    canvas.drawCircle(Offset(cx + 9, cy), 1.6, dot);
    final diamond = Path()
      ..moveTo(cx, cy - 4)
      ..lineTo(cx + 4.5, cy)
      ..lineTo(cx, cy + 4)
      ..lineTo(cx - 4.5, cy)
      ..close();
    canvas.drawPath(
      diamond,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(_OrnamentPainter old) => old.color != color;
}

/// Yeşil tonlu yuvarlak kare içinde ikon (mockup'taki ikon kutuları).
class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    required this.icon,
    this.size = 48,
    this.iconSize,
    this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final double size;
  final double? iconSize;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.3);
    final tile = Material(
      color: AppColors.goldFaint,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(
            icon,
            size: iconSize ?? size * 0.5,
            color: AppColors.goldInk,
          ),
        ),
      ),
    );
    if (tooltip == null) return tile;
    return Tooltip(message: tooltip!, child: tile);
  }
}

/// Paketli soluk SVG çizimler (assets/illustrations). Dekoratif —
/// ekran okuyucudan gizlenir, dokunma almaz.
class Illustration extends StatelessWidget {
  const Illustration._(this.asset, {this.width});
  const Illustration.mosqueHeader({double? width})
    : this._('assets/illustrations/mosque_header.svg', width: width);
  const Illustration.mosqueFooter({double? width})
    : this._('assets/illustrations/mosque_footer.svg', width: width);
  const Illustration.emptyVideo({double? width})
    : this._('assets/illustrations/empty_video.svg', width: width);

  final String asset;
  final double? width;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(child: SvgPicture.asset(asset, width: width)),
  );
}

/// Tesbih ikonu (halka halinde 12 tane) — Phosphor'da karşılığı yok.
class TasbihIcon extends StatelessWidget {
  const TasbihIcon({super.key, this.size = 24, this.color});
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _TasbihPainter(color ?? IconTheme.of(context).color!),
  );
}

class _TasbihPainter extends CustomPainter {
  _TasbihPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * 0.36;
    final bead = size.width * 0.085;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.06;
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      canvas.drawCircle(
        c + Offset(math.cos(a) * r, math.sin(a) * r),
        bead,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TasbihPainter old) => old.color != color;
}

/// Beyaz kart + soluk yeşil kenarlık + çok hafif yeşil gölge.
///
/// [onTap] verildiğinde basışta hafif ölçek-küçülme (~0.97) geri bildirimi
/// uygulanır. "Hareketi azalt" açıkken bu efekt atlanır.
class AppCard extends StatefulWidget {
  const AppCard({super.key, required this.child, this.padding, this.onTap});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  @override
  State<AppCard> createState() => _AppCardState();
}

const _cardRadius = BorderRadius.all(Radius.circular(22));

class _AppCardState extends State<AppCard> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (widget.onTap == null) return;
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    // Gölge Material'ın DIŞINDA: `Ink` içindeki gölge şekilsiz şeffaf
    // Material'da köşelerde kare iz bırakıyordu.
    final card = DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: _cardRadius,
        boxShadow: AppColors.cardShadow,
      ),
      child: Material(
        color: AppColors.emerald900,
        shape: RoundedRectangleBorder(
          borderRadius: _cardRadius,
          side: BorderSide(color: AppColors.line, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          child: Padding(
            padding: widget.padding ?? const EdgeInsets.all(18),
            child: widget.child,
          ),
        ),
      ),
    );

    if (widget.onTap == null || reduceMotion) return card;

    return AnimatedScale(
      scale: _pressed ? 0.97 : 1.0,
      duration: AppDurations.fast,
      curve: AppDurations.easeOut,
      child: card,
    );
  }
}

/// Beyaz→soluk yeşil hero kart, köşede soluk daire filigranı (Günün Ayeti vb.).
class HeroCard extends StatelessWidget {
  const HeroCard({super.key, required this.child, this.height});

  final Widget child;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: AppRadii.lgAll,
        border: Border.all(color: AppColors.line, width: 1.2),
        boxShadow: AppColors.cardShadow,
      ),
      child: Stack(
        children: [
          Positioned(
            right: -36,
            top: -36,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.goldFaint, width: 24),
              ),
            ),
          ),
          Padding(padding: const EdgeInsets.all(22), child: child),
        ],
      ),
    );
  }
}

/// Pill çip; seçiliyken altın dolgu (kategori / zikir / ruh hali seçimi).
///
/// Seçim değişiminde dolgu/kenarlık ve etiket rengi yumuşak geçer (snap
/// değil). [onTap] verildiğinde basışta hafif ölçek-küçülme (~0.96) ile
/// AppCard/QuickAction ile aynı dokunsal dil korunur. "Hareketi azalt"
/// açıkken press efekti atlanır.
class GoldChip extends StatefulWidget {
  const GoldChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<GoldChip> createState() => _GoldChipState();
}

class _GoldChipState extends State<GoldChip> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (widget.onTap == null) return;
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final selected = widget.selected;
    final chip = Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: widget.onTap,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        // Animasyonlu özellikler doğrudan bu konteynerde olmalı; aksi halde
        // (eski sürümde olduğu gibi) renk/kenarlık geçişi hiç çalışmaz.
        child: AnimatedContainer(
          duration: AppDurations.fast,
          curve: AppDurations.easeOut,
          // vertical:10 + 13.5px metin ≈ 40.3px doğal yükseklik. Dokunma hedefi
          // ≥44px kuralını ÇAĞRI YERİ değil chip'in kendisi garanti eder: eskiden
          // her şerit `SizedBox(height: 48)` ile dıştan sabitliyordu ve sistem
          // yazı ölçeği büyüyünce chip 48'i aşıp taşıyordu. minHeight taban
          // sağlar, tavan yoktur — metin büyürse chip birlikte büyür.
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          // Seçili = soluk yeşil zemin + ince yeşil kenarlık (minimal). Dolu
          // koyu yeşil, birden çok seçimde (ilgi alanları) ekranı ağırlaştırıyordu.
          decoration: BoxDecoration(
            color: selected ? AppColors.goldFaint : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AppColors.gold : AppColors.line,
              width: selected ? 1.4 : 1.2,
            ),
          ),
          child: AnimatedDefaultTextStyle(
            duration: AppDurations.fast,
            curve: AppDurations.easeOut,
            style: AppTypography.body(
              size: 13,
              weight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppColors.goldInk : AppColors.cream2,
            ),
            // `Container.alignment` YERİNE Align(width/heightFactor: 1): alignment
            // Container'ı gelen maxWidth'e büyütüyordu → `Wrap` içinde her
            // chip tam genişlik dev bir butona dönüyordu (Ayarlar).
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(widget.label),
            ),
          ),
        ),
      ),
    );

    if (widget.onTap == null || reduceMotion) return chip;
    return AnimatedScale(
      scale: _pressed ? 0.96 : 1.0,
      duration: AppDurations.fast,
      curve: AppDurations.easeOut,
      child: chip,
    );
  }
}

/// Altın kenarlı, ortalanmış Arapça vurgu kutusu.
class AyetFrame extends StatelessWidget {
  const AyetFrame({super.key, required this.arabic, this.fontSize = 28});

  final String arabic;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
      decoration: BoxDecoration(
        borderRadius: AppRadii.mdAll,
        border: Border.all(color: AppColors.line),
        color: AppColors.goldFaint,
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Text(
          arabic,
          textAlign: TextAlign.center,
          style: arabicStyle(size: fontSize),
        ),
      ),
    );
  }
}

/// Markanın çekirdek döngüsünü her ayet yüzeyinde görünür kılan üç-eylemli
/// alt şerit: **Anla · Düşün · Paylaş**. Altın bilinçli olarak kullanılmaz
/// (kıt tutulur); üç eylem eşit ağırlıkta, krem/muted dilinde.
class AyetActionBar extends StatelessWidget {
  const AyetActionBar({
    super.key,
    required this.onUnderstand,
    required this.onReflect,
    required this.onShare,
  });

  final VoidCallback onUnderstand;
  final VoidCallback onReflect;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          _AyetAction(
            icon: PhosphorIconsRegular.bookOpen,
            label: 'Anla',
            onTap: onUnderstand,
          ),
          _AyetAction(
            icon: PhosphorIconsRegular.notePencil,
            label: 'Düşün',
            onTap: onReflect,
          ),
          _AyetAction(
            icon: PhosphorIconsRegular.export,
            label: 'Paylaş',
            onTap: onShare,
          ),
        ],
      ),
    );
  }
}

class _AyetAction extends StatelessWidget {
  const _AyetAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      // AppCard/GoldChip ile aynı desen: InkWell'i şeffaf Material'a sar ki
      // ripple, kartın gradyan zemininden bağımsız tutarlı render edilsin.
      child: Material(
        color: Colors.transparent,
        child: Semantics(
          button: true,
          label: label,
          child: InkWell(
            onTap: onTap,
            // dikey 12 + ikon 20 + 4 + ~14 etiket ≈ 62px → ≥44px dokunma hedefi.
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: AppColors.cream2),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: AppTypography.body(size: 12, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Düşün" adımı — ayet üzerine kısa not aldıran alttan sheet. Notu (boş da
/// olabilir) [onSave]'e geçer; kalıcılık çağırana bırakılır (genellikle
/// koleksiyona `note` ile kaydedilir). Çekirdek döngünün eksik ayağını doldurur.
/// Alt sayfa içeriğinin altına bırakılacak boşluk: [base] + sistem gezinme
/// çubuğu (edge-to-edge) ya da klavye — hangisi büyükse. `showModalBottomSheet`
/// alt güvenli alanı KENDİSİ uygulamaz; içerik 3 tuşlu gezinmede çubuğun
/// altında kalıyordu.
double sheetBottomPadding(BuildContext context, [double base = 20]) {
  final mq = MediaQuery.of(context);
  final inset = mq.viewInsets.bottom > mq.viewPadding.bottom
      ? mq.viewInsets.bottom
      : mq.viewPadding.bottom;
  return base + inset;
}

Future<void> showReflectionSheet(
  BuildContext context, {
  required String reference,
  required Future<void> Function(String note) onSave,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ReflectionSheet(reference: reference, onSave: onSave),
  );
}

class _ReflectionSheet extends StatefulWidget {
  const _ReflectionSheet({required this.reference, required this.onSave});

  final String reference;
  final Future<void> Function(String note) onSave;

  @override
  State<_ReflectionSheet> createState() => _ReflectionSheetState();
}

class _ReflectionSheetState extends State<_ReflectionSheet> {
  final _controller = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onSave(_controller.text.trim());
    } catch (_) {
      // Kayıt (DB insert) başarısız olursa buton "Kaydediliyor…"da asılı kalmasın
      // ve not sessizce kaybolmasın — durumu geri al, kullanıcıyı bilgilendir.
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kaydedilemedi, tekrar deneyin.')),
      );
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: sheetBottomPadding(context),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('DÜŞÜN', style: AppTypography.eyebrow()),
          const SizedBox(height: 8),
          Text(
            'Bu ayet bugün sana ne anlatıyor?',
            style: AppTypography.display(size: 20),
          ),
          const SizedBox(height: 4),
          Text(
            widget.reference,
            style: AppTypography.body(size: 13, color: AppColors.goldInk),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            minLines: 3,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            style: AppTypography.body(size: 15, color: AppColors.cream),
            decoration: InputDecoration(
              hintText:
                  'Düşünceni yaz… (boş bırakırsan yalnızca ayeti kaydederiz)',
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
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(PhosphorIconsRegular.bookmarkSimple, size: 18),
              label: Text(_saving ? 'Kaydediliyor…' : 'Koleksiyona kaydet'),
            ),
          ),
        ],
      ),
    );
  }
}

// `StatBox` (rakam + etiket kutusu) SİLİNDİ: hiçbir çağrı yeri yoktu. Aynı işi
// ana sayfanın `_StreakCard`'ı zaten yapıyor ve ondan fazlası var (dokunulabilir
// kart + `AnimatedCounter`), yani indirgemek işlev kaybı olurdu.

/// Eyebrow + başlık satırı (bölüm etiketi).
class SectionLabel extends StatelessWidget {
  const SectionLabel({
    super.key,
    required this.title,
    this.eyebrow,
    this.trailing,
  });

  final String title;
  final String? eyebrow;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (eyebrow != null) ...[
                Row(
                  children: [
                    // Flexible: büyük yazı ölçeğinde (1.3×, 360 dp) uzun
                    // eyebrow çizgiyle birlikte satırı taşırıyordu.
                    Flexible(
                      child: Text(
                        trUpper(eyebrow!),
                        style: AppTypography.eyebrow(),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Container(
                        height: 1,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              AppColors.goldInk.withValues(alpha: 0.35),
                              AppColors.goldInk.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
              ],
              Text(title, style: AppTypography.display(size: 26)),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Boş durum yer tutucusu (ileride Lottie illüstrasyonu ile değişecek).
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.action,
    this.color,
    this.iconColor,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  /// Mesaj rengi. `null` → tema `muted`'ı (bugünkü davranış). [AppHeader.foreground]
  /// ile aynı gerekçe: kendi sabit zeminini kuran ekranlar geçmek zorunda.
  final Color? color;

  /// Filigran ikon rengi. `null` → `AppColors.goldFaint`.
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 44,
            color: iconColor ?? AppColors.goldInk.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: AppTypography.body(color: color ?? AppColors.muted),
          ),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ).animate().fadeIn(duration: AppDurations.normal),
    );
  }
}

/// İmplicit animasyonlu sayaç (zikir, seri, hedef rakamları).
class AnimatedCounter extends StatelessWidget {
  const AnimatedCounter({super.key, required this.value, this.style});

  final int value;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: AppDurations.slow,
      curve: AppDurations.easeOut,
      builder: (_, v, _) => Text(
        v.round().toString(),
        style:
            (style ?? AppTypography.display(size: 48, color: AppColors.goldInk))
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}

/// Yükleme iskeleti (shimmer).
class ShimmerSkeleton extends StatelessWidget {
  const ShimmerSkeleton({
    super.key,
    this.height = 16,
    this.width = double.infinity,
  });

  final double height;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
          height: height,
          width: width,
          decoration: BoxDecoration(
            color: AppColors.emerald850,
            borderRadius: BorderRadius.circular(8),
          ),
        )
        .animate(onPlay: (c) => c.repeat())
        .shimmer(duration: 1200.ms, color: AppColors.goldFaint);
  }
}

/// Henüz inşa edilmemiş özellik ekranları için ortak placeholder.
/// Tüm 31 ekranın route'u Sprint 0'da buraya gelir; sonraki sprint'lerde
/// gerçek ekranla değiştirilir.
class FeaturePlaceholder extends StatelessWidget {
  const FeaturePlaceholder({
    super.key,
    required this.title,
    required this.description,
    this.icon = PhosphorIconsRegular.sparkle,
  });

  final String title;
  final String description;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppHeader(title: title),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconTile(icon: icon, size: 64, iconSize: 30)
                        .animate()
                        .fadeIn(duration: AppDurations.slow)
                        .scale(begin: const Offset(0.8, 0.8)),
                    const SizedBox(height: 20),
                    Text(
                      description,
                      textAlign: TextAlign.center,
                      style: AppTypography.body(
                        size: 16,
                        color: AppColors.cream2,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Bu ekran yakında geliyor.',
                      style: AppTypography.body(
                        size: 13,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ).animate().fadeIn(duration: AppDurations.normal),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dikey ortalanmış ama SIĞMAZSA kaydırılabilen gövde.
///
/// Zikirmatik / tesbihat / kıble ekranlarının üçü de `Expanded > Column(center)`
/// idi ve `SingleChildScrollView` yoktu: sabit boyutlu daire (280/200/300px) +
/// metin, 640dp yükseklikte zaten sınırdaydı, sistem yazı ölçeği büyüyünce
/// kesin taşıyordu. Ölçek kelepçesi (`app.dart`, maks 1.3×) tek başına yetmez —
/// yatay yönde ve küçük ekranda 1.0×'te bile taşan yerler var.
///
/// [builder] kullanılabilir yüksekliği alır; sabit daire boyutlarını buna göre
/// sınırlamak için kullan (bkz. [dialSize]).
class CenteredScrollBody extends StatelessWidget {
  const CenteredScrollBody({super.key, required this.builder});

  final Widget Function(BuildContext context, double maxHeight) builder;

  /// Sabit daire boyutunu kullanılabilir yüksekliğe göre kırpar.
  /// Yükseklik sonsuzsa (test/kaydırma bağlamı) [preferred] aynen döner.
  static double dialSize(double maxHeight, double preferred) =>
      maxHeight.isFinite ? math.min(preferred, maxHeight * 0.45) : preferred;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: c.maxHeight),
        child: builder(context, c.maxHeight),
      ),
    ),
  );
}

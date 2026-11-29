import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/studio_layers.dart';

/// Video Edit katman durumu. Liste sırası = z-sırası (son = en üstte).
class StudioLayersState {
  const StudioLayersState({
    this.layers = const [],
    this.hidden = const {},
    this.selectedId,
  });

  final List<StudioLayer> layers;

  /// Yalnız editörde gizlenen katmanlar — yayına gitmez.
  final Set<String> hidden;
  final String? selectedId;

  StudioLayer? get selected =>
      layers.where((l) => l.id == selectedId).firstOrNull;

  /// Önizlemede çizilen (gizli olmayan) katmanlar.
  List<StudioLayer> get visible => [
    for (final l in layers)
      if (!hidden.contains(l.id)) l,
  ];

  StudioLayersState copyWith({
    List<StudioLayer>? layers,
    Set<String>? hidden,
    String? selectedId,
    bool clearSelection = false,
  }) => StudioLayersState(
    layers: layers ?? this.layers,
    hidden: hidden ?? this.hidden,
    selectedId: clearSelection ? null : (selectedId ?? this.selectedId),
  );
}

/// Tüm katman mantığı burada (UI saf): ekle, sil, sırala, zamanla, gizle.
class StudioLayersController extends Notifier<StudioLayersState> {
  @override
  StudioLayersState build() => const StudioLayersState();

  /// Eklenen katman en üste gelir ve seçilir. Sınır aşılırsa false.
  bool add(StudioLayer layer) {
    if (state.layers.length >= kMaxLayers) return false;
    if (layer is ImageLayer &&
        state.layers.whereType<ImageLayer>().length >= kMaxImageLayers) {
      return false;
    }
    if (layer is AudioLayer &&
        state.layers.whereType<AudioLayer>().length >= kMaxAudioLayers) {
      return false;
    }
    state = state.copyWith(
      layers: [...state.layers, layer],
      selectedId: layer.id,
    );
    return true;
  }

  void remove(String id) {
    state = StudioLayersState(
      layers: [
        for (final l in state.layers)
          if (l.id != id) l,
      ],
      hidden: {...state.hidden}..remove(id),
      selectedId: state.selectedId == id ? null : state.selectedId,
    );
  }

  void select(String? id) => state = id == null
      ? state.copyWith(clearSelection: true)
      : state.copyWith(selectedId: id);

  /// Ham liste indeksleriyle taşı (0 = en alttaki katman).
  void reorder(int oldIndex, int newIndex) {
    final list = [...state.layers];
    if (oldIndex < 0 || oldIndex >= list.length) return;
    final item = list.removeAt(oldIndex);
    list.insert(newIndex.clamp(0, list.length), item);
    state = state.copyWith(layers: list);
  }

  /// Arayüz listesi en üstteki katmanı ilk satırda gösterir
  /// (`ReorderableListView.onReorderItem` imzası: [newRow] öğe çıkarıldıktan
  /// sonraki hedef satırdır).
  void reorderFromTop(int oldRow, int newRow) {
    final n = state.layers.length;
    reorder(n - 1 - oldRow, n - 1 - newRow);
  }

  void replace(StudioLayer layer) {
    state = state.copyWith(
      layers: [for (final l in state.layers) l.id == layer.id ? layer : l],
    );
  }

  void setFrame(String id, LayerFrame frame) {
    final l = state.layers.where((x) => x.id == id).firstOrNull;
    if (l != null) replace(l.withFrame(frame));
  }

  /// Başlangıç/bitiş — gönderi süresine kırpılır, en az [kMinLayerSpan].
  void setTimes(String id, double start, double end, double durationSec) {
    final l = state.layers.where((x) => x.id == id).firstOrNull;
    if (l == null) return;
    final (s, e) = clampSpan(start, end, durationSec);
    replace(l.withFrame(l.frame.copyWith(startSec: s, endSec: e)));
  }

  /// Süre kısalınca (ör. video kırpıldı) taşan katmanlar içeri çekilir.
  void clampAll(double durationSec) {
    state = state.copyWith(
      layers: [
        for (final l in state.layers)
          l.withFrame(() {
            final (s, e) = clampSpan(
              l.frame.startSec,
              l.frame.endSec,
              durationSec,
            );
            return l.frame.copyWith(startSec: s, endSec: e);
          }()),
      ],
    );
  }

  void toggleHidden(String id) {
    final h = {...state.hidden};
    if (!h.remove(id)) h.add(id);
    state = state.copyWith(hidden: h);
  }

  void clear() => state = const StudioLayersState();

  /// Yerel görsel yolu → yüklenen adres (yayından hemen önce).
  void setImageUrl(String id, String url) {
    final l = state.layers.where((x) => x.id == id).firstOrNull;
    if (l is ImageLayer) replace(l.withUrl(url));
  }
}

/// Aralığı [0, dur] içine al; en az [kMinLayerSpan] (süre izin veriyorsa).
(double, double) clampSpan(double start, double end, double dur) {
  final span = dur < kMinLayerSpan ? dur : kMinLayerSpan;
  final s = start.clamp(0.0, dur - span).toDouble();
  final e = end.clamp(s + span, dur).toDouble();
  return (s, e);
}

final studioLayersProvider =
    NotifierProvider.autoDispose<StudioLayersController, StudioLayersState>(
      StudioLayersController.new,
    );

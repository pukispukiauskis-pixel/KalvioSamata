enum OrnamentType {
  cScroll,
  sScroll,
  doubleSWave,
  circleRing,
  rosette,
  spearhead,
  basket,
  forgedLeaf;

  String get label => switch (this) {
        OrnamentType.cScroll => 'C-elementas',
        OrnamentType.sScroll => 'S-elementas',
        OrnamentType.doubleSWave => 'Dvigubas S / Banga',
        OrnamentType.circleRing => 'Apskritimas (žiedas)',
        OrnamentType.rosette => 'Rozetė',
        OrnamentType.spearhead => 'Ietigalis',
        OrnamentType.basket => 'Krepšelis (kankorėžis)',
        OrnamentType.forgedLeaf => 'Kaltinis lapelis',
      };

  double get defaultWidthMeters => switch (this) {
        OrnamentType.cScroll => 0.28,
        OrnamentType.sScroll => 0.30,
        OrnamentType.doubleSWave => 0.55,
        OrnamentType.circleRing => 0.28,
        OrnamentType.rosette => 0.36,
        OrnamentType.spearhead => 0.14,
        OrnamentType.basket => 0.16,
        OrnamentType.forgedLeaf => 0.22,
      };

  double get defaultHeightMeters => switch (this) {
        OrnamentType.cScroll => 0.38,
        OrnamentType.sScroll => 0.45,
        OrnamentType.doubleSWave => 0.32,
        OrnamentType.circleRing => 0.28,
        OrnamentType.rosette => 0.36,
        OrnamentType.spearhead => 0.24,
        OrnamentType.basket => 0.26,
        OrnamentType.forgedLeaf => 0.30,
      };

  String get catalogMetalId => switch (this) {
        OrnamentType.cScroll => 'forged_c_element',
        OrnamentType.sScroll => 'forged_s_element',
        OrnamentType.doubleSWave => 'forged_double_s',
        OrnamentType.circleRing => 'forged_ring',
        OrnamentType.rosette => 'forged_rosette',
        OrnamentType.spearhead => 'forged_spearhead',
        OrnamentType.basket => 'forged_basket',
        OrnamentType.forgedLeaf => 'forged_leaf',
      };

  double get fallbackWeightKg => switch (this) {
        OrnamentType.cScroll => 0.35,
        OrnamentType.sScroll => 0.45,
        OrnamentType.doubleSWave => 0.65,
        OrnamentType.circleRing => 0.30,
        OrnamentType.rosette => 0.80,
        OrnamentType.spearhead => 0.15,
        OrnamentType.basket => 0.30,
        OrnamentType.forgedLeaf => 0.10,
      };

  double get fallbackPriceEur => switch (this) {
        OrnamentType.cScroll => 2.20,
        OrnamentType.sScroll => 2.80,
        OrnamentType.doubleSWave => 3.80,
        OrnamentType.circleRing => 2.40,
        OrnamentType.rosette => 6.50,
        OrnamentType.spearhead => 1.50,
        OrnamentType.basket => 2.50,
        OrnamentType.forgedLeaf => 1.20,
      };
}

class PlacedOrnament {
  const PlacedOrnament({
    required this.id,
    required this.type,
    required this.centerXMeters,
    required this.centerYMeters,
    required this.widthMeters,
    required this.heightMeters,
    this.rotationRadians = 0.0,
    this.flippedX = false,
  });

  static const double minSizeMeters = 0.08;
  static const double maxSizeMeters = 2.50;

  final String id;
  final OrnamentType type;
  final double centerXMeters;
  final double centerYMeters;
  final double widthMeters;
  final double heightMeters;
  final double rotationRadians;
  final bool flippedX;

  PlacedOrnament copyWith({
    String? id,
    OrnamentType? type,
    double? centerXMeters,
    double? centerYMeters,
    double? widthMeters,
    double? heightMeters,
    double? rotationRadians,
    bool? flippedX,
  }) {
    return PlacedOrnament(
      id: id ?? this.id,
      type: type ?? this.type,
      centerXMeters: centerXMeters ?? this.centerXMeters,
      centerYMeters: centerYMeters ?? this.centerYMeters,
      widthMeters: widthMeters ?? this.widthMeters,
      heightMeters: heightMeters ?? this.heightMeters,
      rotationRadians: rotationRadians ?? this.rotationRadians,
      flippedX: flippedX ?? this.flippedX,
    );
  }
}

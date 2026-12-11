/// Une lecture reçue du compteur toutes les 1 minute (via BLE).
class Reading {
  final int? id;
  final double kwhRestant;
  final double consommationInstantanee; // en W ou kW selon le compteur
  final double? tension; // V
  final double? intensite; // A
  final double? energieTotale; // kWh cumulés
  final double? cosphi;
  final double? frequence; // Hz
  final DateTime timestamp;

  const Reading({
    this.id,
    required this.kwhRestant,
    required this.consommationInstantanee,
    this.tension,
    this.intensite,
    this.energieTotale,
    this.cosphi,
    this.frequence,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'kwh_restant': kwhRestant,
        'consommation': consommationInstantanee,
        'tension': tension,
        'intensite': intensite,
        'energie_totale': energieTotale,
        'cosphi': cosphi,
        'frequence': frequence,
        'timestamp': timestamp.toIso8601String(),
      };

  factory Reading.fromMap(Map<String, dynamic> map) => Reading(
        id: map['id'] as int?,
        kwhRestant: (map['kwh_restant'] as num).toDouble(),
        consommationInstantanee: (map['consommation'] as num).toDouble(),
        tension: (map['tension'] as num?)?.toDouble(),
        intensite: (map['intensite'] as num?)?.toDouble(),
        energieTotale: (map['energie_totale'] as num?)?.toDouble(),
        cosphi: (map['cosphi'] as num?)?.toDouble(),
        frequence: (map['frequence'] as num?)?.toDouble(),
        timestamp: DateTime.parse(map['timestamp'] as String),
      );
}

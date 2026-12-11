enum CreditStatus { recu, envoyeAuCompteur, echec }

/// Un montant reçu par SMS, converti en kWh, et transmis au compteur.
class Credit {
  final int? id;
  final double montant; // montant reçu (FCFA)
  final double kwhConverti;
  final DateTime timestamp;
  final CreditStatus status;

  const Credit({
    this.id,
    required this.montant,
    required this.kwhConverti,
    required this.timestamp,
    this.status = CreditStatus.recu,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'montant': montant,
        'kwh_converti': kwhConverti,
        'timestamp': timestamp.toIso8601String(),
        'status': status.name,
      };

  factory Credit.fromMap(Map<String, dynamic> map) => Credit(
        id: map['id'] as int?,
        montant: (map['montant'] as num).toDouble(),
        kwhConverti: (map['kwh_converti'] as num).toDouble(),
        timestamp: DateTime.parse(map['timestamp'] as String),
        status: CreditStatus.values.firstWhere(
          (s) => s.name == map['status'],
          orElse: () => CreditStatus.recu,
        ),
      );
}

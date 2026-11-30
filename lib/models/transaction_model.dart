class TransactionModel {
  final String id;
  final String errandId;
  final String requesterId;
  final String runnerId;
  final int itemCost;
  final int serviceFee;
  final String itemPayMethod; // 'cash' or 'points'
  final String feePayMethod; // 'cash' or 'points'
  final int pointsToRunner;
  final double hoursEarned;
  final int createdAt;

  const TransactionModel({
    required this.id,
    required this.errandId,
    required this.requesterId,
    required this.runnerId,
    required this.itemCost,
    required this.serviceFee,
    required this.itemPayMethod,
    required this.feePayMethod,
    this.pointsToRunner = 0,
    this.hoursEarned = 0,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'errandId': errandId,
    'requesterId': requesterId,
    'runnerId': runnerId,
    'itemCost': itemCost,
    'serviceFee': serviceFee,
    'itemPayMethod': itemPayMethod,
    'feePayMethod': feePayMethod,
    'pointsToRunner': pointsToRunner,
    'hoursEarned': hoursEarned,
    'createdAt': createdAt,
  };

  factory TransactionModel.fromMap(Map<String, dynamic> map) =>
      TransactionModel(
        id: map['id'] ?? '',
        errandId: map['errandId'] ?? '',
        requesterId: map['requesterId'] ?? '',
        runnerId: map['runnerId'] ?? '',
        itemCost: (map['itemCost'] ?? 0).toInt(),
        serviceFee: (map['serviceFee'] ?? 0).toInt(),
        itemPayMethod: map['itemPayMethod'] ?? 'cash',
        feePayMethod: map['feePayMethod'] ?? 'cash',
        pointsToRunner: (map['pointsToRunner'] ?? 0).toInt(),
        hoursEarned: (map['hoursEarned'] ?? 0).toDouble(),
        createdAt: (map['createdAt'] ?? 0).toInt(),
      );
}

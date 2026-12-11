import 'dart:async';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/credit.dart';
import '../models/reading.dart';

class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  Database? _db;

  // NOUVEAU : signal émis à chaque insertion de crédit, pour permettre à
  // l'UI (écran Notifications) de se rafraîchir automatiquement au lieu de
  // rester figée sur le premier chargement.
  // NOUVEAU : même mécanisme que pour les crédits, mais pour les relevés.
  // Sans ça, l'écran Historique ne se rafraîchissait jamais après son tout
  // premier chargement et continuait d'afficher les relevés capturés au
  // démarrage de l'app, même des heures plus tard.
  final _readingsChangedController = StreamController<void>.broadcast();
  Stream<void> get onReadingsChanged => _readingsChangedController.stream;

  final _creditsChangedController = StreamController<void>.broadcast();
  Stream<void> get onCreditsChanged => _creditsChangedController.stream;

  Future<Database> get database async {
    _db ??= await _init();
    return _db!;
  }

  Future<Database> _init() async {
    final path = join(await getDatabasesPath(), 'e_compteur.db');
    return openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        // Reset de schéma (pas de migration) : désinstaller/vider les données
        // de l'app avant de reflasher, sinon l'ancienne base (sans les
        // nouvelles colonnes) reste en place et les inserts échoueront.
        await db.execute('''
          CREATE TABLE readings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kwh_restant REAL NOT NULL,
            consommation REAL NOT NULL,
            tension REAL,
            intensite REAL,
            energie_totale REAL,
            cosphi REAL,
            frequence REAL,
            timestamp TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE credits (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            montant REAL NOT NULL,
            kwh_converti REAL NOT NULL,
            timestamp TEXT NOT NULL,
            status TEXT NOT NULL
          )
        ''');
      },
    );
  }

  // --- readings ---

  Future<int> insertReading(Reading r) async {
    final db = await database;
    final id = await db.insert('readings', r.toMap()..remove('id'));
    _readingsChangedController.add(null);
    return id;
  }

  Future<List<Reading>> getReadings({int limit = 100}) async {
    final db = await database;
    final rows = await db.query(
      'readings',
      orderBy: 'timestamp DESC',
      limit: limit,
    );
    return rows.map(Reading.fromMap).toList();
  }

  Future<Reading?> getLastReading() async {
    final db = await database;
    final rows =
        await db.query('readings', orderBy: 'timestamp DESC', limit: 1);
    if (rows.isEmpty) return null;
    return Reading.fromMap(rows.first);
  }

  // --- credits ---

  Future<int> insertCredit(Credit c) async {
    final db = await database;
    final id = await db.insert('credits', c.toMap()..remove('id'));
    _creditsChangedController.add(null);
    return id;
  }

  Future<List<Credit>> getCredits({int limit = 50}) async {
    final db = await database;
    final rows = await db.query(
      'credits',
      orderBy: 'timestamp DESC',
      limit: limit,
    );
    return rows.map(Credit.fromMap).toList();
  }
}

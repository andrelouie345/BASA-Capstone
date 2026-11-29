// Verifies SyncLocalRepositorySqlite.mergePull batched multi-row inserts and
// unique-constraint clash fallback with kept local rows.
import 'dart:io';

import 'package:basa_capstone/core/data/local/aral_class_repository_sqlite.dart';
import 'package:basa_capstone/core/data/local/local_database.dart';
import 'package:basa_capstone/core/data/local/sync_local_repository_sqlite.dart';
import 'package:basa_capstone/core/models/aral_class.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SyncLocalRepositorySqlite repo;
  const userId = '00000000-0000-0000-0000-00000000b001';

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    db = await LocalDatabase.instance(Directory.systemTemp.createTempSync('basa_merge_batch_').path);
    repo = SyncLocalRepositorySqlite(db);
  });

  tearDownAll(LocalDatabase.close);

  test('batched mergePull inserts hundreds of rows and preserves unique clash fallback', () async {
    // Local unsent ARAL class that will clash by natural key with a server row.
    await db.insert('schools', {'id': 1, 'school_id': 'S1', 'school_name': 'Batch School'});
    final classRepo = AralClassRepositorySqlite(db);
    await classRepo.insert(const AralClass(
      schoolId: 1,
      schoolYear: '2026-2027',
      className: 'Clash Class',
      gradeLevel: 4,
    ));

    final students = [
      for (var i = 1; i <= 450; i++)
        {
          'id': i,
          'lrn': '888000000${i.toString().padLeft(3, '0')}',
          'last_name': 'Last$i',
          'first_name': 'First$i',
          'sex': i.isEven ? 'F' : 'M',
          'school_id': 1,
        },
    ];
    final classes = [
      {
        'id': 9001,
        'school_id': 1,
        'school_year': '2026-2027',
        'class_name': 'Clash Class',
        'grade_level': 4,
        'row_version': 1,
      },
      {
        'id': 9002,
        'school_id': 1,
        'school_year': '2026-2027',
        'class_name': 'Clean Class',
        'grade_level': 5,
        'row_version': 1,
      },
    ];

    final merge = await repo.mergePull(
      {
        'schools': [
          {'id': 1, 'school_id': 'S1', 'school_name': 'Batch School'},
        ],
        'students': students,
        'aral_classes': classes,
      },
      userId: userId,
      email: 'admin@batch.test',
      discardLocal: false,
    );

    expect(merge.serverRows['students'], 450);
    expect(merge.serverRows['aral_classes'], 1);
    expect(merge.skippedNewClash, 1);
    expect(merge.keptNew, 1);

    final countStudents = (await db.rawQuery('SELECT COUNT(*) AS n FROM students')).first['n'];
    final countClasses = (await db.rawQuery('SELECT COUNT(*) AS n FROM aral_classes')).first['n'];
    expect(countStudents, 450);
    expect(countClasses, 2);
  });
}

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todo/talento_humano/disciplinary_service.dart';

void main() {
  const person = DisciplinaryPerson(
    cedula: '123',
    name: 'Ana Pérez',
    area: 'Operaciones',
    role: 'Auxiliar',
  );

  Map<String, dynamic> data({
    String company = 'EMP_A',
    String reason = '  Puntualidad  ',
    String attention = '  Acordar horario.  ',
    DateTime? date,
    String author = 'gestora',
  }) => DisciplinaryService.pedagogicalRecordData(
    empresaId: company,
    person: person,
    date: date ?? DateTime(2026, 1, 10),
    reason: reason,
    attention: attention,
    createdBy: author,
  );

  test('guarda persona, empresa, fecha, motivo, detalle y responsable', () {
    final payload = data();
    final record = DisciplinaryRecord.fromMap('ped-1', payload);
    expect(payload['personaKey'], 'EMP_A_123');
    expect(payload['creadoPor'], 'gestora');
    expect(payload['creadoAt'], isA<FieldValue>());
    expect(record.empresaId, 'EMP_A');
    expect(record.cedula, '123');
    expect(record.personName, 'Ana Pérez');
    expect(record.reason, 'Puntualidad');
    expect(record.attention, 'Acordar horario.');
    expect(record.receivedAt, DateTime(2026, 1, 10));
    expect(record.isPedagogical, isTrue);
    expect(record.isOpen, isFalse);
    expect(record.isClosed, isFalse);
    expect(record.currentDeadline, isNull);
    expect(record.statusLabel, 'Pedagógico registrado');
    expect(record.sanction, isEmpty);
    expect(record.severity, isEmpty);
    expect(record.attachments, isEmpty);
    expect(payload.keys, isNot(contains('docSolicitud')));
    expect(payload.keys, isNot(contains('fechaDiligencia')));
    expect(data(company: 'EMP_B')['personaKey'], 'EMP_B_123');
  });

  test('rechaza registros incompletos, texto excesivo y fecha futura', () {
    for (final payload in <Map<String, dynamic> Function()>[
      () => data(company: ''),
      () => data(author: ''),
      () => data(reason: '  '),
      () => data(attention: '  '),
      () => data(reason: 'x' * 501),
      () => data(attention: 'x' * 5001),
      () => data(date: DateTime.now().add(const Duration(days: 1))),
    ]) {
      expect(payload, throwsArgumentError);
    }
  });

  test('convive antes y después de un proceso sin alterar sus métricas', () {
    final earlier = DisciplinaryRecord.fromMap(
      'antes',
      data(date: DateTime(2026, 1, 1)),
    );
    final later = DisciplinaryRecord.fromMap(
      'despues',
      data(date: DateTime(2026, 2, 1)),
    );
    final process = DisciplinaryRecord.fromMap('proceso', {
      'empresaId': 'EMP_A',
      'cedula': '123',
      'etapa': DisciplinaryStage.citacion,
      'fechaDiligencia': Timestamp.fromDate(
        DateTime.now().subtract(const Duration(days: 1)),
      ),
    });
    expect(process.isPedagogical, isFalse);
    final metrics = DisciplinaryMetrics.fromRecords([earlier, process, later]);
    expect(metrics.total, 3);
    expect(metrics.pedagogical, 2);
    expect(metrics.inProgress, 1);
    expect(metrics.closed, 0);
    expect(metrics.overdue, 1);
  });

  test('los registros históricos mantienen el flujo disciplinario', () {
    final legacy = DisciplinaryRecord.fromMap('viejo', {
      'etapa': 'cerrado',
      'sancion': DisciplinarySanction.llamadoEscrito,
    });
    expect(legacy.isPedagogical, isFalse);
    expect(legacy.isClosed, isTrue);
    expect(legacy.statusLabel, 'Cerrado');
  });
}

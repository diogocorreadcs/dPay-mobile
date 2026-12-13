import 'package:dpay_mobile/shared/transport_description.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('createTransportDescription', () {
    expect(
      createTransportDescription(artigo: 'do', nomeAluno: ' Pedro ', mes: 3, ano: '2026'),
      'Transporte escolar do aluno Pedro, referente ao mês Março/2026.',
    );
    expect(
      createTransportDescription(artigo: 'da', nomeAluno: 'Ana', mes: 12, ano: '2026'),
      'Transporte escolar da aluna Ana, referente ao mês Dezembro/2026.',
    );
    expect(createTransportDescription(artigo: 'do', nomeAluno: '', mes: 3, ano: '2026'), '');
    expect(createTransportDescription(artigo: 'do', nomeAluno: 'Pedro', mes: 13, ano: '2026'), '');
    expect(createTransportDescription(artigo: 'do', nomeAluno: 'Pedro', mes: 3, ano: '26'), '');
  });

  test('parseTransportDescription', () {
    final ref = parseTransportDescription('Transporte escolar da aluna Ana Lima, referente ao mês marco/2026.');
    expect(ref, (artigo: 'da', nomeAluno: 'Ana Lima', mes: 3, ano: 2026)); // sem acento também vale
    expect(parseTransportDescription('Transporte escolar do aluna Ana, referente ao mês Março/2026.'), isNull);
    expect(parseTransportDescription('Mensalidade de março'), isNull);
  });

  test('nextInstallment', () {
    expect(nextInstallment(3, 2026), (4, 2026));
    expect(nextInstallment(12, 2026), (1, 2027));
    expect(() => nextInstallment(13, 2026), throwsArgumentError);
    expect(() => nextInstallment(12, 9999), throwsArgumentError);
  });

  test('updateInstallmentDescription', () {
    expect(
      updateInstallmentDescription('Transporte escolar do aluno Pedro, referente ao mês Março/2026.', 4, 2026),
      'Transporte escolar do aluno Pedro, referente ao mês Abril/2026.',
    );
    expect(
      updateInstallmentDescription('Van da escola, referente ao mês Dezembro/2026 (ida e volta)', 1, 2027),
      'Van da escola, referente ao mês Janeiro/2027 (ida e volta)',
    );
    expect(updateInstallmentDescription('Mensalidade', 5, 2026), 'Mensalidade\nReferente ao mês Maio/2026.');
    expect(updateInstallmentDescription('  ', 5, 2026), 'Referente ao mês Maio/2026.');
  });

  test('dataPorExtenso', () {
    expect(dataPorExtenso(DateTime(2026, 12, 6)), '06 de Dezembro de 2026');
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:Hamfisted/crowd.dart';
import 'package:Hamfisted/data.dart';
import 'package:Hamfisted/mitpruefen.dart';

void main() {
  setUp(() {
    GlobalData.explanations = {
      for (final q in ['a', 'b', 'c', 'd', 'e', 'f'])
        q: {'status': 'entwurf', 'md': ''},
      'g': {'status': 'bestaetigt', 'md': ''},
      'u': {'status': 'entwurf', 'md': '', 'unsicher': 'Quelle schwach'},
    };
  });

  test('Stand einer Erklärung', () {
    final data = ReviewData({
      'b': (ok: CROWD_MIN_OK, falsch: 0),
      'c': (ok: CROWD_MIN_OK + 3, falsch: 1),
      'd': (ok: CROWD_MIN_OK - 1, falsch: 0),
      'e': (ok: 9, falsch: 0),
    }, {
      'e': Vote.ok,
      'f': Vote.falsch,
    });
    expect(data.statusOf('a'), ReviewStatus.open);
    expect(data.statusOf('b'), ReviewStatus.enough);
    // ein Einwand wiegt schwerer als viele Zustimmungen
    expect(data.statusOf('c'), ReviewStatus.disputed);
    expect(data.statusOf('d'), ReviewStatus.open);
    // die eigene Stimme steht vor allem anderen
    expect(data.statusOf('e'), ReviewStatus.mineOk);
    expect(data.statusOf('f'), ReviewStatus.mineWrong);
    expect(data.statusOf('g'), ReviewStatus.confirmed);
  });

  test('zu prüfen: umstrittene zuerst, dann unsichere, Erledigtes nicht', () {
    final data = ReviewData({
      'b': (ok: CROWD_MIN_OK, falsch: 0),
      'c': (ok: 0, falsch: 1),
    }, {
      'f': Vote.falsch,
    });
    expect(data.toReview(['a', 'b', 'c', 'f', 'g', 'u']), ['c', 'u', 'a']);
  });

  test('ohne Server: nur der Stand der App-Version', () {
    expect(ReviewData.offline.online, isFalse);
    expect(ReviewData.offline.statusOf('a'), ReviewStatus.open);
    expect(ReviewData.offline.statusOf('g'), ReviewStatus.confirmed);
  });
}
